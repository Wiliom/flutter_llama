import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../models/chat_message.dart';
import '../models/mcp_tool.dart';
import '../models/conversation_state.dart';
import 'mcp_client_service.dart';
import 'llama_service.dart';
import 'grammar_service.dart';

/// The Orchestrator implements the ReAct (Reason + Act) loop.
///
/// Flow:
/// 1. User sends a message
/// 2. Build prompt with system message (including tool definitions) + history
/// 3. Run LLM inference
/// 4. Parse output:
///    a. If text response -> display to user, done
///    b. If tool call -> execute via MCP -> inject result -> goto 3
/// 5. Maximum loop iterations to prevent infinite cycles
class OrchestratorService extends ChangeNotifier {
  final LlamaService _llamaService;
  final McpClientService _mcpClient;
  final Uuid _uuid = const Uuid();

  /// Maximum number of tool call iterations before forcing a text response.
  static const int maxToolIterations = 5;

  // --- State ---
  final List<ChatMessage> _messages = [];
  OrchestratorState _state = OrchestratorState.idle;
  String? _activeToolName;
  String _currentStreamedText = '';

  // --- Public Getters ---
  List<ChatMessage> get messages => List.unmodifiable(_messages);
  OrchestratorState get state => _state;
  String? get activeToolName => _activeToolName;
  String get currentStreamedText => _currentStreamedText;

  OrchestratorService({
    required LlamaService llamaService,
    required McpClientService mcpClient,
  })  : _llamaService = llamaService,
        _mcpClient = mcpClient;

  /// Processes a user message through the full ReAct loop.
  Future<void> processUserMessage(String userInput) async {
    if (_state != OrchestratorState.idle) return;

    // Add user message to history
    _addMessage(ChatMessage(
      id: _uuid.v4(),
      role: MessageRole.user,
      content: userInput,
      timestamp: DateTime.now(),
    ));

    await _runReActLoop();
  }

  /// Clears the conversation history.
  void clearConversation() {
    _messages.clear();
    _setState(OrchestratorState.idle);
    notifyListeners();
  }

  // --- ReAct Loop ---

  Future<void> _runReActLoop() async {
    int iterations = 0;

    while (iterations < maxToolIterations) {
      iterations++;

      // Phase 1: Thinking - run LLM inference
      _setState(OrchestratorState.thinking);
      _currentStreamedText = '';

      String llmOutput;
      try {
        llmOutput = await _runInference();
      } catch (e) {
        _addAssistantMessage(
          'I encountered an error during inference: $e',
          AssistantPhase.answering,
        );
        _setState(OrchestratorState.error);
        return;
      }

      // Phase 2: Parse the output
      final parseResult = GrammarService.parseOutput(llmOutput);

      if (!parseResult.isToolCall) {
        // Plain text response - we're done
        _addAssistantMessage(
          parseResult.textResponse ?? llmOutput,
          AssistantPhase.answering,
        );
        _setState(OrchestratorState.idle);
        return;
      }

      // Phase 3: Acting - execute tool call
      _activeToolName = parseResult.toolName;
      _setState(OrchestratorState.acting);

      // Validate the tool exists
      final tool = _findTool(parseResult.toolName!);
      if (tool == null) {
        _injectToolResult(
          parseResult.toolName!,
          'Error: Tool "${parseResult.toolName}" not found. '
              'Available tools: ${_mcpClient.tools.map((t) => t.name).join(', ')}',
          isError: true,
        );
        continue;
      }

      // Validate arguments
      final validationErrors =
          GrammarService.validateArgs(tool, parseResult.args!);
      if (validationErrors.isNotEmpty) {
        _injectToolResult(
          parseResult.toolName!,
          'Error: Invalid arguments - ${validationErrors.join(', ')}',
          isError: true,
        );
        continue;
      }

      // Add the assistant's tool call to history (not shown to user as raw JSON)
      _addMessage(ChatMessage(
        id: _uuid.v4(),
        role: MessageRole.assistant,
        content: 'Using tool: ${parseResult.toolName}',
        timestamp: DateTime.now(),
        phase: AssistantPhase.acting,
        toolName: parseResult.toolName,
        toolCall: {'tool': parseResult.toolName, 'args': parseResult.args},
      ));

      // Execute the tool
      try {
        final result = await _mcpClient.callTool(
          parseResult.toolName!,
          parseResult.args!,
        );

        _injectToolResult(
          parseResult.toolName!,
          result.textContent,
          isError: result.isError,
        );
      } catch (e) {
        _injectToolResult(
          parseResult.toolName!,
          'Error executing tool: $e',
          isError: true,
        );
      }

      _activeToolName = null;

      // Phase 4: Answering - loop back to let LLM synthesize
      _setState(OrchestratorState.answering);
    }

    // Max iterations reached
    _addAssistantMessage(
      'I was unable to complete the task within the maximum number of tool calls. '
      'Please try rephrasing your request.',
      AssistantPhase.answering,
    );
    _setState(OrchestratorState.idle);
  }

  /// Runs LLM inference using streaming for real-time feedback.
  Future<String> _runInference() async {
    final prompt = _buildPrompt();
    final buffer = StringBuffer();

    await for (final token in _llamaService.generateStream(
      prompt: prompt,
      temperature: 0.7,
      maxTokens: 1024,
      topP: 0.9,
      stopSequences: ['</s>', '<|end|>', '<|eot_id|>', '<|user|>'],
    )) {
      buffer.write(token);
      _currentStreamedText = buffer.toString();
      notifyListeners();
    }

    return buffer.toString();
  }

  /// Builds the full prompt with system message, tool definitions, and history.
  String _buildPrompt() {
    final buffer = StringBuffer();

    // System prompt with tool definitions
    buffer.writeln('<|system|>');
    buffer.writeln(_buildSystemPrompt());
    buffer.writeln('</s>');

    // Conversation history
    for (final msg in _messages) {
      buffer.writeln(msg.toPromptString('chatml'));
    }

    // Prompt for assistant response
    buffer.write('<|assistant|>\n');

    return buffer.toString();
  }

  /// Builds the system prompt including tool definitions from MCP.
  String _buildSystemPrompt() {
    final buffer = StringBuffer();

    buffer.writeln(
        'You are a helpful AI assistant with access to external tools.');
    buffer.writeln(
        'When the user asks something that requires a tool, respond with a JSON tool call.');
    buffer.writeln(
        'When you can answer directly without a tool, respond with plain text.');
    buffer.writeln();

    final tools = _mcpClient.tools;
    if (tools.isNotEmpty) {
      buffer.writeln('## Available Tools');
      buffer.writeln();
      buffer.writeln(
          'To use a tool, respond with ONLY a JSON object in this exact format:');
      buffer.writeln('{"tool": "<tool_name>", "args": {<arguments>}}');
      buffer.writeln();
      buffer.writeln('Available tools:');
      for (final tool in tools) {
        buffer.write(tool.toPromptDescription());
      }
      buffer.writeln();
      buffer.writeln('IMPORTANT RULES:');
      buffer.writeln(
          '- If using a tool, respond with ONLY the JSON object, nothing else.');
      buffer.writeln(
          '- If answering directly, respond with plain text, do NOT wrap in JSON.');
      buffer.writeln(
          '- After receiving a tool result, synthesize it into a natural response.');
    } else {
      buffer.writeln(
          'No external tools are currently available. Answer questions directly.');
    }

    return buffer.toString();
  }

  /// Finds a tool by name from the MCP tools list.
  McpTool? _findTool(String name) {
    try {
      return _mcpClient.tools.firstWhere((t) => t.name == name);
    } catch (_) {
      return null;
    }
  }

  /// Injects a tool result into the conversation history.
  void _injectToolResult(String toolName, String content,
      {bool isError = false}) {
    _addMessage(ChatMessage(
      id: _uuid.v4(),
      role: MessageRole.tool,
      content: isError ? 'ERROR: $content' : content,
      timestamp: DateTime.now(),
      toolName: toolName,
    ));
  }

  void _addAssistantMessage(String content, AssistantPhase phase) {
    _addMessage(ChatMessage(
      id: _uuid.v4(),
      role: MessageRole.assistant,
      content: content,
      timestamp: DateTime.now(),
      phase: phase,
    ));
  }

  void _addMessage(ChatMessage message) {
    _messages.add(message);
    notifyListeners();
  }

  void _setState(OrchestratorState newState) {
    _state = newState;
    notifyListeners();
  }
}
