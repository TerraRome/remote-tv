import 'package:flutter/material.dart';

/// Shown once the handshake completes: the TV is displaying the code.
///
/// Entering the code and sending the secret is T5b.
final class PairingPinDialog extends StatelessWidget {
  final String deviceName;

  const PairingPinDialog({super.key, required this.deviceName});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Pair with $deviceName'),
      content: const Text(
        'A pairing code is showing on your TV. Entering it is not wired up yet.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
