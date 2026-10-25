import 'package:flutter/material.dart';

final class PairingSuccessView extends StatelessWidget {
  const PairingSuccessView({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.check_circle,
              color: theme.colorScheme.primary,
              size: 64,
            ),
            const SizedBox(height: 16),
            Text('Paired', style: theme.textTheme.titleLarge),
          ],
        ),
      ),
    );
  }
}
