import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;
import 'package:flutter_llama_mcp/services/mcp_client_service.dart';
import 'package:flutter_llama_mcp/models/mcp_tool.dart';

void main() {
  group('McpClientService', () {
    late http_testing.MockClient mockClient;

    /// Creates a mock HTTP client that simulates MCP server responses.
    http_testing.MockClient createMockMcpServer({
      Map<String, dynamic>? initializeResult,
      List<Map<String, dynamic>>? tools,
      Map<String, dynamic>? toolCallResult,
    }) {
      return http_testing.MockClient((request) async {
        if (request.method == 'GET') {
          // SSE endpoint - return empty
          return http.Response('', 200);
        }

        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final method = body['method'] as String;
        final id = body['id'];

        switch (method) {
          case 'initialize':
            return http.Response(
              jsonEncode({
                'jsonrpc': '2.0',
                'id': id,
                'result': initializeResult ??
                    {
                      'protocolVersion': '2025-03-26',
                      'capabilities': {'tools': {}},
                      'serverInfo': {
                        'name': 'test-server',
                        'version': '1.0.0',
                      },
                    },
              }),
              200,
              headers: {'mcp-session-id': 'test-session-123'},
            );

          case 'notifications/initialized':
            return http.Response('', 200);

          case 'tools/list':
            return http.Response(
              jsonEncode({
                'jsonrpc': '2.0',
                'id': id,
                'result': {
                  'tools': tools ??
                      [
                        {
                          'name': 'get_weather',
                          'description':
                              'Get current weather for a given city',
                          'inputSchema': {
                            'type': 'object',
                            'properties': {
                              'city': {
                                'type': 'string',
                                'description': 'City name',
                              },
                            },
                            'required': ['city'],
                          },
                        },
                        {
                          'name': 'search',
                          'description': 'Search the web',
                          'inputSchema': {
                            'type': 'object',
                            'properties': {
                              'query': {
                                'type': 'string',
                                'description': 'Search query',
                              },
                            },
                            'required': ['query'],
                          },
                        },
                      ],
                },
              }),
              200,
            );

          case 'tools/call':
            final params = body['params'] as Map<String, dynamic>;
            final toolName = params['name'] as String;
            return http.Response(
              jsonEncode({
                'jsonrpc': '2.0',
                'id': id,
                'result': toolCallResult ??
                    {
                      'content': [
                        {
                          'type': 'text',
                          'text': 'Result for $toolName',
                        },
                      ],
                    },
              }),
              200,
            );

          default:
            return http.Response(
              jsonEncode({
                'jsonrpc': '2.0',
                'id': id,
                'error': {
                  'code': -32601,
                  'message': 'Method not found: $method',
                },
              }),
              200,
            );
        }
      });
    }

    test('connects and lists tools', () async {
      mockClient = createMockMcpServer();
      final service = McpClientService(
        serverUrl: 'http://localhost:3000/mcp',
        httpClient: mockClient,
      );

      final tools = await service.connect();

      expect(tools.length, 2);
      expect(tools[0].name, 'get_weather');
      expect(tools[1].name, 'search');
      expect(service.sessionId, 'test-session-123');
    });

    test('calls a tool and returns result', () async {
      mockClient = createMockMcpServer(
        toolCallResult: {
          'content': [
            {'type': 'text', 'text': '15°C, Sunny'},
          ],
        },
      );
      final service = McpClientService(
        serverUrl: 'http://localhost:3000/mcp',
        httpClient: mockClient,
      );

      await service.connect();
      final result = await service.callTool('get_weather', {'city': 'Paris'});

      expect(result.isError, isFalse);
      expect(result.textContent, '15°C, Sunny');
      expect(result.toolName, 'get_weather');
    });

    test('handles tool call error', () async {
      mockClient = createMockMcpServer(
        toolCallResult: {
          'content': [
            {'type': 'text', 'text': 'City not found'},
          ],
          'isError': true,
        },
      );
      final service = McpClientService(
        serverUrl: 'http://localhost:3000/mcp',
        httpClient: mockClient,
      );

      await service.connect();
      final result =
          await service.callTool('get_weather', {'city': 'InvalidCity'});

      expect(result.isError, isTrue);
    });

    test('handles server error response', () async {
      mockClient = http_testing.MockClient((_) async {
        return http.Response('Internal Server Error', 500);
      });

      final service = McpClientService(
        serverUrl: 'http://localhost:3000/mcp',
        httpClient: mockClient,
      );

      expect(() => service.connect(), throwsA(isA<McpException>()));
    });

    test('disconnect cleans up state', () async {
      mockClient = createMockMcpServer();
      final service = McpClientService(
        serverUrl: 'http://localhost:3000/mcp',
        httpClient: mockClient,
      );

      await service.connect();
      expect(service.tools.length, 2);

      await service.disconnect();
      expect(service.tools, isEmpty);
      expect(service.sessionId, isNull);
    });
  });

  group('McpTool', () {
    test('parses from JSON', () {
      final tool = McpTool.fromJson({
        'name': 'calculator',
        'description': 'Perform calculations',
        'inputSchema': {
          'type': 'object',
          'properties': {
            'expression': {
              'type': 'string',
              'description': 'Math expression',
            },
          },
          'required': ['expression'],
        },
      });

      expect(tool.name, 'calculator');
      expect(tool.description, 'Perform calculations');
      expect(tool.inputSchema['properties'], isNotNull);
    });

    test('generates prompt description', () {
      final tool = McpTool(
        name: 'get_weather',
        description: 'Get current weather',
        inputSchema: {
          'type': 'object',
          'properties': {
            'city': {
              'type': 'string',
              'description': 'City name',
            },
          },
          'required': ['city'],
        },
      );

      final desc = tool.toPromptDescription();
      expect(desc, contains('get_weather'));
      expect(desc, contains('Get current weather'));
      expect(desc, contains('city'));
      expect(desc, contains('(required)'));
    });
  });

  group('ToolResult', () {
    test('extracts text content', () {
      final result = ToolResult.fromJson('test_tool', {
        'content': [
          {'type': 'text', 'text': 'Line 1'},
          {'type': 'text', 'text': 'Line 2'},
          {'type': 'image', 'text': 'base64data'},
        ],
      });

      expect(result.textContent, 'Line 1\nLine 2');
      expect(result.content.length, 3);
    });
  });
}
