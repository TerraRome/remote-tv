import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/enums/remote_command.dart';
import '../../../discovery/domain/entities/tv_device.dart';
import '../bloc/remote_bloc.dart';
import '../bloc/remote_event.dart';
import '../bloc/remote_state.dart';
import '../../domain/entities/saved_tv.dart';
import '../widgets/remote_dpad.dart';
import '../widgets/remote_rocker.dart';
import '../widgets/remote_round_button.dart';
import '../widgets/remote_sheets.dart';
import '../widgets/remote_tokens.dart';

/// Follows the engine through [RemoteBloc]; it takes no device of its own.
final class RemotePage extends StatelessWidget {
  const RemotePage({super.key});

  void _send(BuildContext context, RemoteCommand command) {
    context.read<RemoteBloc>().add(RemoteCommandIssued(command));
  }

  /// Back from the list returns here; choosing a TV replaces the stack.
  void _switchTv(BuildContext context) => context.push('/discovery');

  void _pairAgain(BuildContext context, SavedTv tv) {
    context.push(
      '/pair/${tv.id}',
      extra: TvDevice(
        id: tv.id,
        name: tv.name,
        ipAddress: tv.host,
        port: tv.port,
        deviceType: 'android_tv',
      ),
    );
  }

  Future<void> _forget(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Lupakan TV ini?'),
        content: const Text(
          'TV akan dihapus dari daftar. Untuk memakainya lagi kamu perlu '
          'pairing ulang.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Lupakan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final router = GoRouter.of(context);
    await context.read<RemoteBloc>().forget();
    router.go('/discovery');
  }

  void _showMore(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          RemoteMoreSheet(onCommand: (command) => _send(context, command)),
    );
  }

  void _showNumpad(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          RemoteNumpadSheet(onCommand: (command) => _send(context, command)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<RemoteBloc, RemoteState>(
      listenWhen: (previous, current) => current is RemoteCommandRejected,
      listener: (context, state) {
        if (state case RemoteCommandRejected(:final message)) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(message)));
        }
      },
      builder: (context, state) {
        final ready = state.status == RemoteConnectionStatus.ready;
        final tv = state.tv;
        return Scaffold(
          backgroundColor: RemoteTokens.page,
          body: SafeArea(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  _TopBar(
                    title: tv?.name ?? '',
                    onSwitchTv: () => _switchTv(context),
                    onForget: () => _forget(context),
                  ),
                  _StatusArea(
                    status: state.status,
                    onRetry: () => context.read<RemoteBloc>().retry(),
                    onSwitchTv: () => _switchTv(context),
                    onPairAgain: () {
                      if (tv != null) _pairAgain(context, tv);
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(17, 8, 16, 24),
                    child: _RemoteCard(
                      ready: ready,
                      onSend: (command) => _send(context, command),
                      onMore: () => _showMore(context),
                      onNumpad: () => _showNumpad(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Title and menu; the menu works whatever the connection status.
final class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.onSwitchTv,
    required this.onForget,
  });

  final String title;
  final VoidCallback onSwitchTv;
  final VoidCallback onForget;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 11, 12, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
                color: RemoteTokens.ink,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          PopupMenuButton<VoidCallback>(
            tooltip: 'Menu',
            icon: const Icon(Icons.more_vert),
            iconColor: RemoteTokens.ink,
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              PopupMenuItem(value: onSwitchTv, child: const Text('Ganti TV')),
              PopupMenuItem(value: onForget, child: const Text('Lupakan TV')),
            ],
          ),
        ],
      ),
    );
  }
}

/// Why the buttons are off, and what the user can do about it.
final class _StatusArea extends StatelessWidget {
  const _StatusArea({
    required this.status,
    required this.onRetry,
    required this.onSwitchTv,
    required this.onPairAgain,
  });

  final RemoteConnectionStatus status;
  final VoidCallback onRetry;
  final VoidCallback onSwitchTv;
  final VoidCallback onPairAgain;

  @override
  Widget build(BuildContext context) {
    Widget primary(String label, VoidCallback onPressed) => FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: RemoteTokens.accent,
        foregroundColor: Colors.white,
      ),
      onPressed: onPressed,
      child: Text(label),
    );
    Widget secondary(String label, VoidCallback onPressed) => TextButton(
      style: TextButton.styleFrom(foregroundColor: RemoteTokens.accent),
      onPressed: onPressed,
      child: Text(label),
    );

    final (message, actions) = switch (status) {
      RemoteConnectionStatus.ready => (null, const <Widget>[]),
      RemoteConnectionStatus.connecting => (
        'Menyambungkan...',
        const <Widget>[],
      ),
      RemoteConnectionStatus.unreachable => (
        'TV tidak terjangkau',
        [primary('Coba lagi', onRetry), secondary('Ganti TV', onSwitchTv)],
      ),
      RemoteConnectionStatus.pairingRequired => (
        'TV menolak sambungan tersimpan',
        [
          primary('Pairing ulang', onPairAgain),
          secondary('Coba lagi', onRetry),
        ],
      ),
    };
    if (message == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: RemoteTokens.ink),
            ),
          ),
          if (actions.isNotEmpty)
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              children: actions,
            ),
        ],
      ),
    );
  }
}

/// The white card holding the tab strip and every control.
final class _RemoteCard extends StatelessWidget {
  const _RemoteCard({
    required this.ready,
    required this.onSend,
    required this.onMore,
    required this.onNumpad,
  });

  final bool ready;
  final ValueChanged<RemoteCommand> onSend;
  final VoidCallback onMore;
  final VoidCallback onNumpad;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: RemoteTokens.cardWidth,
      decoration: BoxDecoration(
        color: RemoteTokens.card,
        borderRadius: BorderRadius.circular(RemoteTokens.cardRadius),
        boxShadow: RemoteTokens.cardShadow,
      ),
      child: Column(
        children: [
          const _TabStrip(),
          const SizedBox(height: 41),
          // Row 1: Power (red) left, Home right.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 21),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                RemoteRoundButton(
                  icon: Icons.power_settings_new,
                  background: ready
                      ? RemoteTokens.power
                      : RemoteTokens.power.withValues(alpha: 0.5),
                  foreground: Colors.white,
                  onPressed: ready ? () => onSend(RemoteCommand.power) : null,
                ),
                RemoteRoundButton(
                  icon: Icons.home_outlined,
                  onPressed: ready ? () => onSend(RemoteCommand.home) : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: RemoteTokens.rowGap),
          // Row 2: Mute · Search (was the mic) · More.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 21),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                RemoteRoundButton(
                  icon: Icons.volume_off,
                  onPressed: ready ? () => onSend(RemoteCommand.mute) : null,
                ),
                RemoteRoundButton(
                  icon: Icons.search,
                  onPressed: ready ? () => onSend(RemoteCommand.search) : null,
                ),
                RemoteRoundButton(
                  icon: Icons.more_horiz,
                  onPressed: ready ? onMore : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: RemoteTokens.rowGap),
          // Row 3: Vol rocker, D-pad, Ch rocker.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 21),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                RemoteRocker(
                  label: 'Vol',
                  enabled: ready,
                  onUp: () => onSend(RemoteCommand.volumeUp),
                  onDown: () => onSend(RemoteCommand.volumeDown),
                ),
                Expanded(
                  child: Center(
                    child: RemoteDpad(
                      enabled: ready,
                      onUp: () => onSend(RemoteCommand.up),
                      onDown: () => onSend(RemoteCommand.down),
                      onLeft: () => onSend(RemoteCommand.left),
                      onRight: () => onSend(RemoteCommand.right),
                      onOk: () => onSend(RemoteCommand.ok),
                    ),
                  ),
                ),
                RemoteRocker(
                  label: 'Ch',
                  enabled: ready,
                  onUp: () => onSend(RemoteCommand.channelUp),
                  onDown: () => onSend(RemoteCommand.channelDown),
                ),
              ],
            ),
          ),
          const SizedBox(height: RemoteTokens.rowGap),
          // Row 4: Back · 123 · (keyboard slot, hidden until B3).
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 21),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                RemoteRoundButton(
                  icon: Icons.arrow_back,
                  onPressed: ready ? () => onSend(RemoteCommand.back) : null,
                ),
                RemoteRoundButton(
                  icon: Icons.dialpad,
                  onPressed: ready ? onNumpad : null,
                ),
                // The mockup's third slot is the on-screen keyboard, which is
                // B3. Keeping the row balanced with an inert placeholder would
                // be a dead button, so the row is centred on two controls.
                const SizedBox(width: RemoteTokens.buttonSize),
              ],
            ),
          ),
          const SizedBox(height: 39),
        ],
      ),
    );
  }
}

/// `Remote | Touchpad | Apps` strip from the mockup.
///
/// Only the Remote tab is implemented; the other two are marked as coming later
/// rather than pretending to work.
final class _TabStrip extends StatelessWidget {
  const _TabStrip();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget label(String text, {required bool selected}) => Text(
      text,
      style: theme.textTheme.bodyMedium?.copyWith(
        fontSize: 16,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        color: selected ? RemoteTokens.ink : RemoteTokens.inkMuted,
      ),
    );

    return Container(
      height: RemoteTokens.tabStripHeight,
      width: double.infinity,
      decoration: const BoxDecoration(
        color: RemoteTokens.tabStrip,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(RemoteTokens.cardRadius),
          topRight: Radius.circular(RemoteTokens.cardRadius),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      // Shrinks rather than overflows with large text on a narrow phone.
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final (text, selected) in const [
            ('Remote', true),
            ('Touchpad', false),
            ('Apps', false),
          ])
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: label(text, selected: selected),
              ),
            ),
        ],
      ),
    );
  }
}
