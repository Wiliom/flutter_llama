import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models/conversation_state.dart';
import 'models/mcp_tool.dart';
import 'services/mcp_client_service.dart';
import 'services/llama_service.dart';
import 'services/orchestrator_service.dart';
import 'screens/chat_screen.dart';
import 'screens/settings_screen.dart';

/// Root application widget that initializes services and provides them
/// to the widget tree via Provider.
class FlutterLlamaMcpApp extends StatefulWidget {
  const FlutterLlamaMcpApp({super.key});

  @override
  State<FlutterLlamaMcpApp> createState() => _FlutterLlamaMcpAppState();
}

class _FlutterLlamaMcpAppState extends State<FlutterLlamaMcpApp> {
  late LlamaService _llamaService;
  McpClientService? _mcpClient;
  OrchestratorService? _orchestrator;

  String _mcpServerUrl = 'http://localhost:3000/mcp';
  String _mcpApiKey = '';
  String _modelPath = '';
  bool _isInitializing = true;
  String? _initError;

  @override
  void initState() {
    super.initState();
    _llamaService = LlamaService();
    _loadSettingsAndInitialize();
  }

  Future<void> _loadSettingsAndInitialize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _mcpServerUrl =
          prefs.getString('mcp_server_url') ?? 'http://localhost:3000/mcp';
      _mcpApiKey = prefs.getString('mcp_api_key') ?? '';
      _modelPath = prefs.getString('model_path') ?? '';

      _initializeServices();

      // Auto-load model if a saved path exists
      if (_modelPath.isNotEmpty) {
        try {
          await _llamaService.loadModel(modelPath: _modelPath);
        } catch (e) {
          print('Failed to auto-load model: $e');
        }
      }

      setState(() {
        _isInitializing = false;
      });
    } catch (e) {
      setState(() {
        _isInitializing = false;
        _initError = 'Failed to load settings: $e';
      });
    }
  }

  void _initializeServices() {
    // Dispose old instances
    _mcpClient?.dispose();

    _mcpClient = McpClientService(
      serverUrl: _mcpServerUrl,
      apiKey: _mcpApiKey.isEmpty ? null : _mcpApiKey,
    );
    _orchestrator = OrchestratorService(
      llamaService: _llamaService,
      mcpClient: _mcpClient!,
    );

    // Auto-connect to MCP server
    unawaited(() async {
      try {
        await _mcpClient!.connect();
      } catch (e) {
        print('MCP connection failed: $e');
      }
    }());
  }

  Future<void> _onSettingsSaved(
      String mcpUrl, String? mcpApiKey, String modelPath) async {
    final urlChanged = mcpUrl != _mcpServerUrl;
    final apiKeyChanged = (mcpApiKey ?? '') != _mcpApiKey;
    final modelChanged = modelPath != _modelPath;

    setState(() {
      _mcpServerUrl = mcpUrl;
      _mcpApiKey = mcpApiKey ?? '';
      _modelPath = modelPath;
    });

    // Re-initialize MCP client if URL or API key changed
    if (urlChanged || apiKeyChanged) {
      _initializeServices();
    }

    // Load model if path changed
    if (modelChanged && modelPath.isNotEmpty) {
      try {
        await _llamaService.loadModel(modelPath: modelPath);
      } catch (e) {
        print('Failed to load model: $e');
      }
    }
  }

  @override
  void dispose() {
    _mcpClient?.dispose();
    _llamaService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isInitializing) {
      return MaterialApp(
        theme: _buildTheme(),
        home: const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    if (_initError != null) {
      return MaterialApp(
        theme: _buildTheme(),
        home: Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, size: 48, color: Colors.red),
                const SizedBox(height: 16),
                Text(_initError!),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () {
                    setState(() {
                      _initError = null;
                      _isInitializing = true;
                    });
                    _loadSettingsAndInitialize();
                  },
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: _orchestrator!),
        Provider.value(value: _mcpClient!),
        Provider.value(value: _llamaService),
      ],
      child: MaterialApp(
        title: 'Flutter Llama MCP',
        theme: _buildTheme(),
        darkTheme: _buildDarkTheme(),
        themeMode: ThemeMode.system,
        home: const ChatScreen(),
        routes: {
          '/settings': (context) => SettingsScreen(
                mcpServerUrl: _mcpServerUrl,
                mcpApiKey: _mcpApiKey,
                modelPath: _modelPath,
                isModelLoaded: _llamaService.isModelLoaded,
                isConnected: _mcpClient?.connectionState ==
                    McpConnectionState.connected,
                onSave: _onSettingsSaved,
              ),
        },
      ),
    );
  }

  ThemeData _buildTheme() {
    return ThemeData(
      colorSchemeSeed: Colors.indigo,
      useMaterial3: true,
      brightness: Brightness.light,
    );
  }

  ThemeData _buildDarkTheme() {
    return ThemeData(
      colorSchemeSeed: Colors.indigo,
      useMaterial3: true,
      brightness: Brightness.dark,
    );
  }
}
