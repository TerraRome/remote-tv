import 'package:flutter/material.dart';

final class PairingErrorView extends StatelessWidget {
  final String message;

  /// The TV rejected the code we sent; it now shows a different one.
  final bool codeRejected;
  final VoidCallback onRetry;

  const PairingErrorView({
    super.key,
    required this.message,
    required this.onRetry,
    this.codeRejected = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(
                  codeRejected ? Icons.pin_outlined : Icons.error_outline,
                  color: colors.error,
                  size: 64,
                ),
                const SizedBox(height: 16),
                Text(
                  codeRejected ? 'That code did not match' : 'Pairing failed',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  codeRejected
                      ? 'Your TV is now showing a new code. Start over and '
                            'enter the new one.'
                      : message,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (codeRejected) ...[
                  const SizedBox(height: 8),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: Text(codeRejected ? 'Try again' : 'Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
