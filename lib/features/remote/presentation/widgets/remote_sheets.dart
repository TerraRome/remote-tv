import 'package:flutter/material.dart';

import '../../../../core/enums/remote_command.dart';
import 'remote_tokens.dart';

/// The "More" sheet from the mockup (node `4003:483`).
///
/// The mockup's 3×4 grid lists twelve items, six of which have no key code in
/// `remotemessage.proto`. Those are omitted rather than rendered as dead
/// buttons — see `docs/UI_RESEARCH.md` for the per-item table.
final class RemoteMoreSheet extends StatelessWidget {
  const RemoteMoreSheet({super.key, required this.onCommand});

  final ValueChanged<RemoteCommand> onCommand;

  static const _items = <(String, RemoteCommand)>[
    ('Search', RemoteCommand.search),
    ('Menu', RemoteCommand.menu),
    ('Info', RemoteCommand.info),
    ('Guide', RemoteCommand.guide),
    ('AD/Sub', RemoteCommand.audioDescription),
    ('Input', RemoteCommand.input),
    ('Settings', RemoteCommand.settings),
    ('Return', RemoteCommand.back),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: 272,
      padding: const EdgeInsets.fromLTRB(25, 14, 25, 16),
      decoration: BoxDecoration(
        color: RemoteTokens.tabStrip,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('More', style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          Wrap(
            spacing: 18,
            runSpacing: 15,
            children: [
              for (final (label, command) in _items)
                _Pill(
                  label: label,
                  onTap: () {
                    onCommand(command);
                    Navigator.of(context).maybePop();
                  },
                ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: 164,
            height: 40,
            child: TextButton(
              style: TextButton.styleFrom(
                backgroundColor: RemoteTokens.dangerSoft,
                foregroundColor: RemoteTokens.danger,
                shape: const StadiumBorder(),
              ),
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('Cancel'),
            ),
          ),
        ],
      ),
    );
  }
}

final class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 63.8,
      height: 31.5,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(25),
        child: InkWell(
          borderRadius: BorderRadius.circular(25),
          onTap: onTap,
          child: Center(
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: RemoteTokens.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The "123" numpad sheet from the mockup (node `4003:481`).
final class RemoteNumpadSheet extends StatelessWidget {
  const RemoteNumpadSheet({super.key, required this.onCommand});

  final ValueChanged<RemoteCommand> onCommand;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 248,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: RemoteTokens.tabStrip,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final row in const [
            [RemoteCommand.digit1, RemoteCommand.digit2, RemoteCommand.digit3],
            [RemoteCommand.digit4, RemoteCommand.digit5, RemoteCommand.digit6],
            [RemoteCommand.digit7, RemoteCommand.digit8, RemoteCommand.digit9],
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [for (final command in row) _digit(context, command)],
              ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _iconButton(
                context,
                Icons.backspace_outlined,
                RemoteTokens.accent,
                () => onCommand(RemoteCommand.delete),
              ),
              _digit(context, RemoteCommand.digit0),
              _iconButton(
                context,
                Icons.close,
                const Color(0xFFE83939),
                () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _digit(BuildContext context, RemoteCommand command) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 43.66,
      height: 43.66,
      child: Material(
        color: Colors.white,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => onCommand(command),
          child: Center(
            child: Text(
              command.digitLabel ?? '',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: RemoteTokens.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _iconButton(
    BuildContext context,
    IconData icon,
    Color color,
    VoidCallback onTap,
  ) {
    return SizedBox(
      width: 43.66,
      height: 43.66,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Center(child: Icon(icon, size: 20, color: color)),
        ),
      ),
    );
  }
}

/// Small helper so the numpad rows can be written as data.
extension RemoteCommandDigitLabel on RemoteCommand {
  String? get digitLabel => switch (this) {
    RemoteCommand.digit0 => '0',
    RemoteCommand.digit1 => '1',
    RemoteCommand.digit2 => '2',
    RemoteCommand.digit3 => '3',
    RemoteCommand.digit4 => '4',
    RemoteCommand.digit5 => '5',
    RemoteCommand.digit6 => '6',
    RemoteCommand.digit7 => '7',
    RemoteCommand.digit8 => '8',
    RemoteCommand.digit9 => '9',
    _ => null,
  };
}
