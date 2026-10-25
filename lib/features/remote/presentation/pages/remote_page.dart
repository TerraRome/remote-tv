import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/enums/remote_command.dart';
import '../../../../di/injection.dart';
import '../../../discovery/domain/entities/tv_device.dart';
import '../bloc/remote_bloc.dart';
import '../bloc/remote_event.dart';
import '../bloc/remote_state.dart';
import '../widgets/remote_dpad.dart';
import '../widgets/remote_rocker.dart';
import '../widgets/remote_round_button.dart';
import '../widgets/remote_sheets.dart';
import '../widgets/remote_tokens.dart';

final class RemotePage extends StatelessWidget {
  final TvDevice device;

  const RemotePage({super.key, required this.device});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<RemoteBloc>(
      create: (context) {
        final bloc = getIt<RemoteBloc>();
        bloc.add(RemoteDeviceChanged(device));
        return bloc;
      },
      child: _RemoteView(device: device),
    );
  }
}

final class _RemoteView extends StatelessWidget {
  final TvDevice device;

  const _RemoteView({required this.device});

  void _send(BuildContext context, RemoteCommand command) {
    context.read<RemoteBloc>().add(RemoteCommandIssued(command));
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
    context.read<RemoteBloc>().add(const RemoteForgetRequested());
    context.go('/discovery');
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
      listenWhen: (previous, current) =>
          current is RemoteCommandRejected || current is RemotePairingRequired,
      listener: (context, state) {
        switch (state) {
          case RemoteCommandRejected(:final message):
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text(message)));
          case RemotePairingRequired(:final reason):
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text('Perlu pairing ulang: $reason'),
                  action: SnackBarAction(
                    label: 'Pairing',
                    onPressed: () => context.go('/discovery'),
                  ),
                ),
              );
          default:
            break;
        }
      },
      builder: (context, state) {
        final ready = state.status == RemoteConnectionStatus.ready;
        return Scaffold(
          backgroundColor: RemoteTokens.page,
          body: SafeArea(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  _TopBar(
                    title: ready ? state.device.name : 'Not Connected',
                    status: state.status,
                    onBack: () => context.go('/discovery'),
                    onSwitchTv: () => context.go('/discovery'),
                    onForget: () => _forget(context),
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

/// App bar from the mockup: back arrow, title, three trailing glyphs.
final class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.status,
    required this.onBack,
    required this.onSwitchTv,
    required this.onForget,
  });

  final String title;
  final RemoteConnectionStatus status;
  final VoidCallback onBack;
  final VoidCallback onSwitchTv;
  final VoidCallback onForget;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 11, 12, 4),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            height: 48,
            child: IconButton(
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back, size: 24),
              color: RemoteTokens.ink,
              tooltip: 'Kembali',
            ),
          ),
          const SizedBox(width: 0),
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
          if (status != RemoteConnectionStatus.ready)
            IconButton(
              onPressed: () => _showHelp(context),
              icon: const Icon(Icons.help_outline, size: 20),
              color: RemoteTokens.inkMuted,
              tooltip: 'Bantuan',
            ),
          IconButton(
            onPressed: onSwitchTv,
            icon: const Icon(Icons.cast, size: 20),
            color: const Color(0xFFBABABA),
            tooltip: 'Ganti TV',
          ),
          IconButton(
            onPressed: onForget,
            icon: const Icon(Icons.more_horiz, size: 20),
            color: RemoteTokens.inkMuted,
            tooltip: 'Lupakan TV',
          ),
        ],
      ),
    );
  }

  void _showHelp(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Belum tersambung'),
        content: Text(switch (status) {
          RemoteConnectionStatus.connecting => 'Sedang menyambungkan ke TV…',
          RemoteConnectionStatus.reconnecting =>
            'Menyambung ulang. Pastikan TV menyala dan satu Wi-Fi.',
          RemoteConnectionStatus.pairingRequired =>
            'TV menolak sertifikat kita. Pairing ulang diperlukan.',
          _ =>
            'TV tidak ditemukan. Pastikan TV menyala dan satu Wi-Fi '
                'dengan HP.',
        }),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Tutup'),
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
      child: Row(
        children: [
          label('Remote', selected: true),
          const Spacer(),
          label('Touchpad', selected: false),
          const Spacer(),
          label('Apps', selected: false),
        ],
      ),
    );
  }
}
