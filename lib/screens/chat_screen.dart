import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/chat_message.dart';
import '../models/conversation_state.dart';
import '../services/orchestrator_service.dart';
import '../services/mcp_client_service.dart';
import '../widgets/chat_bubble.dart';
import '../widgets/tool_indicator.dart';
import '../widgets/connection_status.dart';
import 'settings_screen.dart';

/// Main chat screen with three visual states: Thinking, Acting, Answering.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _inputFocus = FocusNode();

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _sendMessage() {
    final text = _inputController.text.trim();
    if (text.isEmpty) return;

    final orchestrator = context.read<OrchestratorService>();
    if (orchestrator.state != OrchestratorState.idle) return;

    _inputController.clear();
    orchestrator.processUserMessage(text);
    _inputFocus.requestFocus();
  }

  void _openSettings() {
    final mcpClient = context.read<McpClientService>();

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => SettingsScreen(
          mcpServerUrl: mcpClient.serverUrl,
          modelPath: '', // Managed at app level
          isModelLoaded: true,
          isConnected:
              mcpClient.connectionState == McpConnectionState.connected,
          onSave: (url, modelPath) {
            // Settings changes are handled at the app level
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Flutter Llama MCP'),
        actions: [
          Consumer<McpClientService>(
            builder: (context, mcpClient, _) => ConnectionStatus(
              connectionState: mcpClient.connectionState,
              toolCount: mcpClient.tools.length,
              onTap: _openSettings,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: _openSettings,
          ),
          Consumer<OrchestratorService>(
            builder: (context, orchestrator, _) => IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: orchestrator.state == OrchestratorState.idle
                  ? orchestrator.clearConversation
                  : null,
              tooltip: 'Clear conversation',
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          // Chat messages list
          Expanded(
            child: Consumer<OrchestratorService>(
              builder: (context, orchestrator, _) {
                _scrollToBottom();
                return _buildMessageList(orchestrator);
              },
            ),
          ),

          // Status indicator
          Consumer<OrchestratorService>(
            builder: (context, orchestrator, _) => ToolIndicator(
              state: orchestrator.state,
              toolName: orchestrator.activeToolName,
            ),
          ),

          // Streaming text preview (during generation)
          Consumer<OrchestratorService>(
            builder: (context, orchestrator, _) {
              if (orchestrator.state == OrchestratorState.thinking &&
                  orchestrator.currentStreamedText.isNotEmpty) {
                return _buildStreamingPreview(orchestrator.currentStreamedText);
              }
              return const SizedBox.shrink();
            },
          ),

          // Input area
          _buildInputArea(),
        ],
      ),
    );
  }

  Widget _buildMessageList(OrchestratorService orchestrator) {
    final messages = orchestrator.messages;

    if (messages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.smart_toy_outlined,
                size: 64,
                color: Theme.of(context).colorScheme.outline,
              ),
              const SizedBox(height: 16),
              Text(
                'Local-First AI Agent',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: Theme.of(context).colorScheme.outline,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                'Ask me anything. I can use external tools '
                'via MCP to help answer your questions.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.outline,
                    ),
              ),
            ],
          ),
        ),
      );
    }

    // Filter out tool messages and acting assistant messages
    final visibleMessages = messages
        .where((m) =>
            m.role != MessageRole.tool &&
            m.role != MessageRole.system &&
            m.phase != AssistantPhase.acting)
        .toList();

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: visibleMessages.length,
      itemBuilder: (context, index) {
        return ChatBubble(message: visibleMessages[index]);
      },
    );
  }

  Widget _buildStreamingPreview(String text) {
    // Don't show if it looks like JSON (tool call in progress)
    if (text.trimLeft().startsWith('{')) {
      return const SizedBox.shrink();
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.8,
        ),
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(16),
            topRight: Radius.circular(16),
            bottomRight: Radius.circular(16),
            bottomLeft: Radius.circular(4),
          ),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface.withAlpha(180),
            fontSize: 15,
            fontStyle: FontStyle.italic,
          ),
        ),
      ),
    );
  }

  Widget _buildInputArea() {
    return Consumer<OrchestratorService>(
      builder: (context, orchestrator, _) {
        final isProcessing = orchestrator.state != OrchestratorState.idle;

        return Container(
          padding: EdgeInsets.only(
            left: 12,
            right: 8,
            top: 8,
            bottom: MediaQuery.of(context).padding.bottom + 8,
          ),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border(
              top: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _inputController,
                  focusNode: _inputFocus,
                  enabled: !isProcessing,
                  decoration: InputDecoration(
                    hintText: isProcessing
                        ? 'Processing...'
                        : 'Type your message...',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide.none,
                    ),
                    filled: true,
                    fillColor:
                        Theme.of(context).colorScheme.surfaceContainerHighest,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _sendMessage(),
                  maxLines: 4,
                  minLines: 1,
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: isProcessing ? null : _sendMessage,
                icon: const Icon(Icons.send),
                tooltip: 'Send',
              ),
            ],
          ),
        );
      },
    );
  }
}
