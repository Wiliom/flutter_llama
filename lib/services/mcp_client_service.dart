import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import '../models/mcp_tool.dart';
import '../models/conversation_state.dart';

/// MCP Client implementing HTTP+SSE transport with JSON-RPC 2.0.
///
/// Handles the full MCP lifecycle:
/// 1. Initialize handshake
/// 2. List available tools
/// 3. Execute tool calls
/// 4. Manage SSE connection for server notifications
class McpClientService {
  final String serverUrl;
  final String? apiKey;
  final http.Client _httpClient;
  final Uuid _uuid = const Uuid();

  String? _sessionId;
  List<McpTool> _tools = [];
  McpConnectionState _connectionState = McpConnectionState.disconnected;
  StreamSubscription<String>? _sseSubscription;

  /// Stream controller for connection state changes.
  final _connectionStateController =
      StreamController<McpConnectionState>.broadcast();

  /// Stream controller for log messages from the server.
  final _logController = StreamController<String>.broadcast();

  McpClientService({
    required this.serverUrl,
    this.apiKey,
    http.Client? httpClient,
  }) : _httpClient = httpClient ?? http.Client();

  // --- Public Getters ---

  McpConnectionState get connectionState => _connectionState;
  Stream<McpConnectionState> get connectionStateStream =>
      _connectionStateController.stream;
  Stream<String> get logStream => _logController.stream;
  List<McpTool> get tools => List.unmodifiable(_tools);
  String? get sessionId => _sessionId;

  // --- MCP Lifecycle ---

  /// Connects to the MCP server: initializes, lists tools, starts SSE.
  Future<List<McpTool>> connect() async {
    _setConnectionState(McpConnectionState.connecting);
    try {
      await _initialize();
      _tools = await _listTools();
      _startSseListener();
      _setConnectionState(McpConnectionState.connected);
      return _tools;
    } catch (e) {
      _setConnectionState(McpConnectionState.error);
      _logController.add('Connection error: $e');
      rethrow;
    }
  }

  /// Disconnects from the MCP server and cleans up resources.
  Future<void> disconnect() async {
    await _sseSubscription?.cancel();
    _sseSubscription = null;
    _sessionId = null;
    _tools = [];
    _setConnectionState(McpConnectionState.disconnected);
  }

  /// Calls a tool on the MCP server and returns the result.
  Future<ToolResult> callTool(String toolName, Map<String, dynamic> args) async {
    final response = await _sendJsonRpc('tools/call', {
      'name': toolName,
      'arguments': args,
    });

    if (response.containsKey('error')) {
      final error = response['error'] as Map<String, dynamic>;
      return ToolResult(
        toolName: toolName,
        content: [
          ToolContent(type: 'text', text: error['message'] as String? ?? 'Unknown error')
        ],
        isError: true,
      );
    }

    final result = response['result'] as Map<String, dynamic>;
    return ToolResult.fromJson(toolName, result);
  }

  // --- Private Methods ---

  /// MCP initialize handshake (JSON-RPC 2.0).
  Future<void> _initialize() async {
    final response = await _sendJsonRpc('initialize', {
      'protocolVersion': '2025-03-26',
      'capabilities': {
        'tools': {'listChanged': true},
      },
      'clientInfo': {
        'name': 'flutter_llama_mcp',
        'version': '1.0.0',
      },
    });

    if (response.containsKey('error')) {
      throw McpException(
          'Initialize failed: ${response['error']['message']}');
    }

    final result = response['result'] as Map<String, dynamic>;
    _sessionId = result['sessionId'] as String?;

    // Send initialized notification
    await _sendNotification('notifications/initialized', {});

    _logController.add(
        'MCP initialized. Server: ${result['serverInfo']?['name'] ?? 'unknown'}');
  }

  /// Retrieves the list of available tools from the MCP server.
  Future<List<McpTool>> _listTools() async {
    final response = await _sendJsonRpc('tools/list', {});

    if (response.containsKey('error')) {
      throw McpException(
          'tools/list failed: ${response['error']['message']}');
    }

    final result = response['result'] as Map<String, dynamic>;
    final toolsList = result['tools'] as List<dynamic>? ?? [];

    final tools = toolsList
        .map((t) => McpTool.fromJson(t as Map<String, dynamic>))
        .toList();

    _logController.add('Discovered ${tools.length} tools: '
        '${tools.map((t) => t.name).join(', ')}');

    return tools;
  }

  /// Sends a JSON-RPC 2.0 request to the MCP server.
  Future<Map<String, dynamic>> _sendJsonRpc(
      String method, Map<String, dynamic> params) async {
    final requestId = _uuid.v4();
    final body = jsonEncode({
      'jsonrpc': '2.0',
      'id': requestId,
      'method': method,
      'params': params,
    });

    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (apiKey != null && apiKey!.isNotEmpty) {
      headers['Authorization'] = 'Bearer $apiKey';
    }
    if (_sessionId != null) {
      headers['Mcp-Session-Id'] = _sessionId!;
    }

    final uri = Uri.parse(serverUrl);
    final response = await _httpClient.post(uri, headers: headers, body: body);

    if (response.statusCode != 200) {
      throw McpException(
          'HTTP ${response.statusCode}: ${response.reasonPhrase}');
    }

    // Extract session ID from response header if present
    final respSessionId = response.headers['mcp-session-id'];
    if (respSessionId != null) {
      _sessionId = respSessionId;
    }

    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// Sends a JSON-RPC 2.0 notification (no id, no response expected).
  Future<void> _sendNotification(
      String method, Map<String, dynamic> params) async {
    final body = jsonEncode({
      'jsonrpc': '2.0',
      'method': method,
      'params': params,
    });

    final headers = <String, String>{
      'Content-Type': 'application/json',
    };
    if (apiKey != null && apiKey!.isNotEmpty) {
      headers['Authorization'] = 'Bearer $apiKey';
    }
    if (_sessionId != null) {
      headers['Mcp-Session-Id'] = _sessionId!;
    }

    final uri = Uri.parse(serverUrl);
    // Fire-and-forget for notifications
    try {
      await _httpClient.post(uri, headers: headers, body: body);
    } catch (_) {
      // Notifications are best-effort
    }
  }

  /// Starts listening for SSE events from the MCP server.
  void _startSseListener() {
    final uri = Uri.parse(serverUrl);
    final request = http.Request('GET', uri);
    request.headers['Accept'] = 'text/event-stream';
    if (apiKey != null && apiKey!.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $apiKey';
    }
    if (_sessionId != null) {
      request.headers['Mcp-Session-Id'] = _sessionId!;
    }

    _httpClient.send(request).then((streamedResponse) {
      if (streamedResponse.statusCode != 200) {
        _logController.add('SSE connection failed: ${streamedResponse.statusCode}');
        return;
      }

      _sseSubscription = streamedResponse.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
        (line) {
          _handleSseLine(line);
        },
        onError: (error) {
          _logController.add('SSE error: $error');
        },
        onDone: () {
          _logController.add('SSE connection closed');
        },
      );
    }).catchError((error) {
      _logController.add('SSE connection error: $error');
    });
  }

  /// Parses incoming SSE lines and handles server notifications.
  void _handleSseLine(String line) {
    if (line.isEmpty || line.startsWith(':')) return; // Comment or keep-alive

    if (line.startsWith('data: ')) {
      final data = line.substring(6);
      try {
        final json = jsonDecode(data) as Map<String, dynamic>;
        final method = json['method'] as String?;

        if (method == 'notifications/tools/list_changed') {
          _logController.add('Tools list changed, refreshing...');
          _listTools().then((tools) {
            _tools = tools;
          });
        } else if (method == 'logging/message') {
          final params = json['params'] as Map<String, dynamic>?;
          _logController.add(
              'Server log [${params?['level']}]: ${params?['data']}');
        }
      } catch (_) {
        // Ignore malformed SSE data
      }
    }
  }

  void _setConnectionState(McpConnectionState state) {
    _connectionState = state;
    _connectionStateController.add(state);
  }

  /// Releases all resources.
  void dispose() {
    disconnect();
    _connectionStateController.close();
    _logController.close();
    _httpClient.close();
  }
}

class McpException implements Exception {
  final String message;
  const McpException(this.message);

  @override
  String toString() => 'McpException: $message';
}
