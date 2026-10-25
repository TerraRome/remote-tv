import 'package:flutter/material.dart';

import '../bloc/remote_state.dart';

/// Short connection indicator: a coloured dot plus a word.
///
/// Lives in the app bar so it never covers the buttons, and stays readable at
/// small sizes.
final class RemoteStatusBanner extends StatelessWidget {
  const RemoteStatusBanner({super.key, required this.status});

  final RemoteConnectionStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (color, label) = switch (status) {
      RemoteConnectionStatus.ready => (Colors.green, 'Tersambung'),
      RemoteConnectionStatus.connecting => (Colors.amber, 'Menyambungkan...'),
      RemoteConnectionStatus.reconnecting => (
        Colors.amber,
        'Menyambung ulang...',
      ),
      RemoteConnectionStatus.pairingRequired => (colors.error, 'Perlu pairing'),
      RemoteConnectionStatus.failed => (colors.error, 'Gagal'),
      RemoteConnectionStatus.disconnected => (
        colors.onSurfaceVariant,
        'Tidak tersambung',
      ),
    };

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
