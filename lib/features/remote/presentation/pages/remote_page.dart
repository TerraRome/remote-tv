import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/enums/remote_command.dart';
import '../../../../di/injection.dart';
import '../../../discovery/domain/entities/tv_device.dart';
import '../bloc/remote_bloc.dart';
import '../bloc/remote_event.dart';
import '../bloc/remote_state.dart';
import '../widgets/remote_channel_buttons.dart';
import '../widgets/remote_dpad.dart';
import '../widgets/remote_power_button.dart';
import '../widgets/remote_status_banner.dart';
import '../widgets/remote_volume_bar.dart';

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
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ready ? state.device.name : 'Tidak tersambung'),
                RemoteStatusBanner(status: state.status),
              ],
            ),
            actions: [
              PopupMenuButton<String>(
                onSelected: (value) {
                  switch (value) {
                    case 'forget':
                      _forget(context);
                    case 'switch':
                      context.go('/discovery');
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'switch', child: Text('Ganti TV')),
                  PopupMenuItem(value: 'forget', child: Text('Lupakan TV ini')),
                ],
              ),
            ],
          ),
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RemotePowerButton(
                      enabled: ready,
                      onPressed: () => _send(context, RemoteCommand.power),
                    ),
                    const SizedBox(height: 32),
                    RemoteVolumeBar(
                      enabled: ready,
                      onVolumeUp: () => _send(context, RemoteCommand.volumeUp),
                      onVolumeDown: () =>
                          _send(context, RemoteCommand.volumeDown),
                      onMute: () => _send(context, RemoteCommand.mute),
                    ),
                    const SizedBox(height: 24),
                    RemoteChannelButtons(
                      enabled: ready,
                      onChannelUp: () =>
                          _send(context, RemoteCommand.channelUp),
                      onChannelDown: () =>
                          _send(context, RemoteCommand.channelDown),
                    ),
                    const SizedBox(height: 24),
                    RemoteDpad(
                      enabled: ready,
                      onUp: () => _send(context, RemoteCommand.up),
                      onDown: () => _send(context, RemoteCommand.down),
                      onLeft: () => _send(context, RemoteCommand.left),
                      onRight: () => _send(context, RemoteCommand.right),
                      onOk: () => _send(context, RemoteCommand.ok),
                      onBack: () => _send(context, RemoteCommand.back),
                      onHome: () => _send(context, RemoteCommand.home),
                      onMenu: () => _send(context, RemoteCommand.menu),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
