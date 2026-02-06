/// Roles in the conversation.
enum MessageRole { system, user, assistant, tool }

/// The processing phase of an assistant message.
enum AssistantPhase { thinking, acting, answering }

/// A single message in the conversation history.
class ChatMessage {
  final String id;
  final MessageRole role;
  final String content;
  final DateTime timestamp;

  /// Only relevant for assistant messages.
  final AssistantPhase? phase;

  /// Name of the tool being called or that returned a result.
  final String? toolName;

  /// The raw tool call JSON (for debugging / display).
  final Map<String, dynamic>? toolCall;

  const ChatMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.timestamp,
    this.phase,
    this.toolName,
    this.toolCall,
  });

  ChatMessage copyWith({
    String? content,
    AssistantPhase? phase,
  }) {
    return ChatMessage(
      id: id,
      role: role,
      content: content ?? this.content,
      timestamp: timestamp,
      phase: phase ?? this.phase,
      toolName: toolName,
      toolCall: toolCall,
    );
  }

  /// Formats the message for the LLM conversation history.
  String toPromptString(String chatTemplate) {
    switch (role) {
      case MessageRole.system:
        return '<|system|>\n$content</s>';
      case MessageRole.user:
        return '<|user|>\n$content</s>';
      case MessageRole.assistant:
        return '<|assistant|>\n$content</s>';
      case MessageRole.tool:
        return '<|user|>\n[Tool Result from $toolName]: $content</s>';
    }
  }
}
