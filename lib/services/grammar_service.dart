import 'dart:convert';
import '../models/mcp_tool.dart';

/// Service for GBNF grammar generation and LLM output parsing.
///
/// Responsible for:
/// 1. Generating GBNF grammars that constrain LLM output to valid formats
/// 2. Parsing LLM output into either text responses or tool calls
/// 3. Validating tool call arguments against tool schemas
class GrammarService {
  /// The static GBNF grammar loaded from assets.
  /// This grammar forces the model to output either plain text or a JSON tool call.
  static const String toolCallGrammar = r'''
root        ::= tool-call | text-response
tool-call   ::= "{" ws "\"tool\"" ws ":" ws string "," ws "\"args\"" ws ":" ws object ws "}"
text-response ::= [^{\n] [^\x00]*
string      ::= "\"" ([^"\\] | "\\" .)* "\""
number      ::= "-"? ([0-9] | [1-9] [0-9]*) ("." [0-9]+)? ([eE] [+-]? [0-9]+)?
boolean     ::= "true" | "false"
null        ::= "null"
value       ::= string | number | boolean | null | object | array
object      ::= "{" ws "}" | "{" ws pair (ws "," ws pair)* ws "}"
pair        ::= string ws ":" ws value
array       ::= "[" ws "]" | "[" ws value (ws "," ws value)* ws "]"
ws          ::= ([ \t\n\r])*
''';

  /// Generates a GBNF grammar dynamically based on available tools.
  ///
  /// This creates a more constrained grammar where tool names are limited
  /// to the actual tools available from the MCP server.
  static String generateDynamicGrammar(List<McpTool> tools) {
    if (tools.isEmpty) {
      // No tools available, only allow text responses
      return r'root ::= [^\x00]+';
    }

    final toolNames =
        tools.map((t) => '"${_escapeGbnfString(t.name)}"').join(' | ');

    return '''
root        ::= tool-call | text-response
tool-call   ::= "{" ws "\\"tool\\"" ws ":" ws tool-name "," ws "\\"args\\"" ws ":" ws object ws "}"
tool-name   ::= $toolNames
text-response ::= [^{\\n] [^\\x00]*
string      ::= "\\"" ([^"\\\\] | "\\\\" .)* "\\""
number      ::= "-"? ([0-9] | [1-9] [0-9]*) ("." [0-9]+)? ([eE] [+-]? [0-9]+)?
boolean     ::= "true" | "false"
null        ::= "null"
value       ::= string | number | boolean | null | object | array
object      ::= "{" ws "}" | "{" ws pair (ws "," ws pair)* ws "}"
pair        ::= string ws ":" ws value
array       ::= "[" ws "]" | "[" ws value (ws "," ws value)* ws "]"
ws          ::= ([ \\t\\n\\r])*
''';
  }

  /// Parses raw LLM output into a structured result.
  ///
  /// Returns [LlmParseResult] with either a text response or a tool call.
  /// This method is designed to be robust against malformed output.
  static LlmParseResult parseOutput(String rawOutput) {
    final trimmed = rawOutput.trim();

    // Attempt to parse as JSON tool call
    if (trimmed.startsWith('{')) {
      try {
        final json = jsonDecode(trimmed) as Map<String, dynamic>;

        // Check for tool call structure
        if (json.containsKey('tool') && json.containsKey('args')) {
          final toolName = json['tool'] as String;
          final args = json['args'] as Map<String, dynamic>;
          return LlmParseResult.toolCall(toolName: toolName, args: args);
        }

        // JSON but not a tool call - treat as text
        return LlmParseResult.text(trimmed);
      } on FormatException {
        // Try to extract JSON from the output (model may have added text around it)
        final jsonMatch = _extractJson(trimmed);
        if (jsonMatch != null) {
          try {
            final json = jsonDecode(jsonMatch) as Map<String, dynamic>;
            if (json.containsKey('tool') && json.containsKey('args')) {
              return LlmParseResult.toolCall(
                toolName: json['tool'] as String,
                args: json['args'] as Map<String, dynamic>,
              );
            }
          } catch (_) {
            // Fall through to text response
          }
        }
        // Malformed JSON - return as text to avoid crashes
        return LlmParseResult.text(trimmed);
      }
    }

    return LlmParseResult.text(trimmed);
  }

  /// Validates tool call arguments against the tool's input schema.
  static List<String> validateArgs(
      McpTool tool, Map<String, dynamic> args) {
    final errors = <String>[];
    final properties =
        tool.inputSchema['properties'] as Map<String, dynamic>? ?? {};
    final required_ =
        (tool.inputSchema['required'] as List<dynamic>?)?.cast<String>() ?? [];

    // Check required fields
    for (final field in required_) {
      if (!args.containsKey(field)) {
        errors.add('Missing required argument: $field');
      }
    }

    // Check types
    for (final entry in args.entries) {
      final schemaProp = properties[entry.key] as Map<String, dynamic>?;
      if (schemaProp == null) continue;

      final expectedType = schemaProp['type'] as String?;
      if (expectedType != null && !_matchesType(entry.value, expectedType)) {
        errors.add(
            'Argument "${entry.key}" has wrong type: expected $expectedType');
      }
    }

    return errors;
  }

  /// Attempts to extract a JSON object from text that may contain surrounding content.
  static String? _extractJson(String text) {
    int braceCount = 0;
    int? start;

    for (int i = 0; i < text.length; i++) {
      if (text[i] == '{') {
        start ??= i;
        braceCount++;
      } else if (text[i] == '}') {
        braceCount--;
        if (braceCount == 0 && start != null) {
          return text.substring(start, i + 1);
        }
      }
    }
    return null;
  }

  static bool _matchesType(dynamic value, String expectedType) {
    switch (expectedType) {
      case 'string':
        return value is String;
      case 'number':
      case 'integer':
        return value is num;
      case 'boolean':
        return value is bool;
      case 'array':
        return value is List;
      case 'object':
        return value is Map;
      default:
        return true;
    }
  }

  static String _escapeGbnfString(String s) {
    return s.replaceAll('"', r'\"').replaceAll('\\', r'\\');
  }
}

/// Result of parsing LLM output.
class LlmParseResult {
  final bool isToolCall;
  final String? textResponse;
  final String? toolName;
  final Map<String, dynamic>? args;

  const LlmParseResult._({
    required this.isToolCall,
    this.textResponse,
    this.toolName,
    this.args,
  });

  factory LlmParseResult.text(String text) => LlmParseResult._(
        isToolCall: false,
        textResponse: text,
      );

  factory LlmParseResult.toolCall({
    required String toolName,
    required Map<String, dynamic> args,
  }) =>
      LlmParseResult._(
        isToolCall: true,
        toolName: toolName,
        args: args,
      );

  @override
  String toString() => isToolCall
      ? 'LlmParseResult.toolCall($toolName, $args)'
      : 'LlmParseResult.text(${textResponse?.substring(0, 50)}...)';
}
