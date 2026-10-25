import 'package:flutter/material.dart';

final class RemoteVolumeBar extends StatelessWidget {
  final VoidCallback onVolumeUp;
  final VoidCallback onVolumeDown;
  final VoidCallback onMute;
  final bool enabled;

  const RemoteVolumeBar({
    super.key,
    required this.onVolumeUp,
    required this.onVolumeDown,
    required this.onMute,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: const Icon(Icons.volume_down),
          tooltip: 'Volume Down',
          onPressed: enabled ? onVolumeDown : null,
        ),
        IconButton(
          icon: const Icon(Icons.volume_off),
          tooltip: 'Mute',
          onPressed: enabled ? onMute : null,
        ),
        IconButton(
          icon: const Icon(Icons.volume_up),
          tooltip: 'Volume Up',
          onPressed: enabled ? onVolumeUp : null,
        ),
      ],
    );
  }
}
