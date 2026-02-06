/// Represents the current state of the orchestrator.
enum OrchestratorState {
  /// Idle, waiting for user input.
  idle,

  /// LLM is generating tokens (thinking / deciding).
  thinking,

  /// A tool call was detected; executing via MCP.
  acting,

  /// LLM is synthesizing the final answer from tool results.
  answering,

  /// An error occurred.
  error,
}

/// Connection status for the MCP server.
enum McpConnectionState {
  disconnected,
  connecting,
  connected,
  error,
}
