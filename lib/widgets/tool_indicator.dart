import 'package:flutter/material.dart';
import '../models/conversation_state.dart';

/// Visual indicator shown when the orchestrator is processing.
///
/// Displays the current state:
/// - Thinking: pulsing brain icon
/// - Acting: tool icon with tool name
/// - Answering: typing indicator
class ToolIndicator extends StatelessWidget {
  final OrchestratorState state;
  final String? toolName;

  const ToolIndicator({
    super.key,
    required this.state,
    this.toolName,
  });

  @override
  Widget build(BuildContext context) {
    if (state == OrchestratorState.idle) {
      return const SizedBox.shrink();
    }

    final (icon, label) = switch (state) {
      OrchestratorState.thinking => (Icons.psychology, 'Thinking...'),
      OrchestratorState.acting => (
          Icons.build_circle,
          'Using tool: ${toolName ?? 'unknown'}'
        ),
      OrchestratorState.answering => (Icons.edit, 'Composing response...'),
      OrchestratorState.error => (Icons.error_outline, 'Error occurred'),
      _ => (Icons.hourglass_empty, ''),
    };

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (state != OrchestratorState.error)
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Icon(icon, size: 16, color: Theme.of(context).colorScheme.error),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onTertiaryContainer,
                fontWeight: FontWeight.w500,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
