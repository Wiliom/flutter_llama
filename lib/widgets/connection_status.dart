import 'package:flutter/material.dart';
import '../models/conversation_state.dart';

/// Displays the MCP server connection status as a colored dot with label.
class ConnectionStatus extends StatelessWidget {
  final McpConnectionState connectionState;
  final int toolCount;
  final VoidCallback? onTap;

  const ConnectionStatus({
    super.key,
    required this.connectionState,
    this.toolCount = 0,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final (color, label) = switch (connectionState) {
      McpConnectionState.disconnected => (Colors.grey, 'Disconnected'),
      McpConnectionState.connecting => (Colors.orange, 'Connecting...'),
      McpConnectionState.connected => (
          Colors.green,
          'Connected ($toolCount tools)'
        ),
      McpConnectionState.error => (Colors.red, 'Connection Error'),
    };

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: color.withAlpha(30),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withAlpha(80)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: color,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
