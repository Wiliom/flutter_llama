import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_llama_mcp/models/chat_message.dart';
import 'package:flutter_llama_mcp/models/conversation_state.dart';

void main() {
  group('ChatMessage', () {
    test('creates user message', () {
      final msg = ChatMessage(
        id: 'test-1',
        role: MessageRole.user,
        content: 'Hello!',
        timestamp: DateTime.now(),
      );
      expect(msg.role, MessageRole.user);
      expect(msg.content, 'Hello!');
    });

    test('creates assistant message with phase', () {
      final msg = ChatMessage(
        id: 'test-2',
        role: MessageRole.assistant,
        content: 'Let me check that.',
        timestamp: DateTime.now(),
        phase: AssistantPhase.thinking,
      );
      expect(msg.phase, AssistantPhase.thinking);
    });

    test('creates tool result message', () {
      final msg = ChatMessage(
        id: 'test-3',
        role: MessageRole.tool,
        content: '15°C, Sunny',
        timestamp: DateTime.now(),
        toolName: 'get_weather',
      );
      expect(msg.toolName, 'get_weather');
    });

    test('copyWith preserves fields', () {
      final original = ChatMessage(
        id: 'test-4',
        role: MessageRole.assistant,
        content: 'original',
        timestamp: DateTime.now(),
        phase: AssistantPhase.thinking,
      );

      final updated = original.copyWith(
        content: 'updated',
        phase: AssistantPhase.answering,
      );

      expect(updated.id, original.id);
      expect(updated.role, original.role);
      expect(updated.content, 'updated');
      expect(updated.phase, AssistantPhase.answering);
    });

    test('toPromptString formats correctly', () {
      final userMsg = ChatMessage(
        id: 'u1',
        role: MessageRole.user,
        content: 'What is the weather?',
        timestamp: DateTime.now(),
      );
      expect(
        userMsg.toPromptString('chatml'),
        contains('<|user|>'),
      );
      expect(
        userMsg.toPromptString('chatml'),
        contains('What is the weather?'),
      );

      final toolMsg = ChatMessage(
        id: 't1',
        role: MessageRole.tool,
        content: '20°C',
        timestamp: DateTime.now(),
        toolName: 'get_weather',
      );
      expect(
        toolMsg.toPromptString('chatml'),
        contains('[Tool Result from get_weather]'),
      );
    });
  });

  group('OrchestratorState', () {
    test('has all expected states', () {
      expect(OrchestratorState.values, containsAll([
        OrchestratorState.idle,
        OrchestratorState.thinking,
        OrchestratorState.acting,
        OrchestratorState.answering,
        OrchestratorState.error,
      ]));
    });
  });

  group('McpConnectionState', () {
    test('has all expected states', () {
      expect(McpConnectionState.values, containsAll([
        McpConnectionState.disconnected,
        McpConnectionState.connecting,
        McpConnectionState.connected,
        McpConnectionState.error,
      ]));
    });
  });
}
