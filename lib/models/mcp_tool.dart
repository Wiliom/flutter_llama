/// Represents a tool definition received from an MCP server.
class McpTool {
  final String name;
  final String description;
  final Map<String, dynamic> inputSchema;

  const McpTool({
    required this.name,
    required this.description,
    required this.inputSchema,
  });

  factory McpTool.fromJson(Map<String, dynamic> json) {
    return McpTool(
      name: json['name'] as String,
      description: json['description'] as String? ?? '',
      inputSchema: json['inputSchema'] as Map<String, dynamic>? ?? {},
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'description': description,
        'inputSchema': inputSchema,
      };

  /// Formats the tool definition for injection into the LLM system prompt.
  String toPromptDescription() {
    final buffer = StringBuffer();
    buffer.writeln('- **$name**: $description');
    final properties = inputSchema['properties'] as Map<String, dynamic>?;
    final required_ =
        (inputSchema['required'] as List<dynamic>?)?.cast<String>() ?? [];
    if (properties != null && properties.isNotEmpty) {
      buffer.writeln('  Arguments:');
      for (final entry in properties.entries) {
        final prop = entry.value as Map<String, dynamic>;
        final type = prop['type'] ?? 'any';
        final desc = prop['description'] ?? '';
        final req = required_.contains(entry.key) ? ' (required)' : '';
        buffer.writeln('    - ${entry.key} ($type$req): $desc');
      }
    }
    return buffer.toString();
  }

  @override
  String toString() => 'McpTool($name)';
}

/// Result from executing a tool via MCP.
class ToolResult {
  final String toolName;
  final List<ToolContent> content;
  final bool isError;

  const ToolResult({
    required this.toolName,
    required this.content,
    this.isError = false,
  });

  factory ToolResult.fromJson(String toolName, Map<String, dynamic> json) {
    final contentList = json['content'] as List<dynamic>? ?? [];
    final content = contentList
        .map((c) => ToolContent.fromJson(c as Map<String, dynamic>))
        .toList();
    return ToolResult(
      toolName: toolName,
      content: content,
      isError: json['isError'] as bool? ?? false,
    );
  }

  /// Returns the text content concatenated together.
  String get textContent {
    return content
        .where((c) => c.type == 'text')
        .map((c) => c.text)
        .join('\n');
  }
}

class ToolContent {
  final String type;
  final String text;

  const ToolContent({required this.type, required this.text});

  factory ToolContent.fromJson(Map<String, dynamic> json) {
    return ToolContent(
      type: json['type'] as String? ?? 'text',
      text: json['text'] as String? ?? '',
    );
  }
}
