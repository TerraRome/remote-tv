import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/enums/remote_command.dart';
import '../../../../di/injection.dart';
import '../../../discovery/domain/entities/tv_device.dart';
import '../bloc/remote_bloc.dart';
import '../bloc/remote_event.dart';
import '../bloc/remote_state.dart';
import '../widgets/remote_power_button.dart';
import '../widgets/remote_volume_bar.dart';
import '../widgets/remote_dpad.dart';
import '../widgets/remote_channel_buttons.dart';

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
      child: const _RemoteView(),
    );
  }
}

final class _RemoteView extends StatelessWidget {
  const _RemoteView();

  void _send(BuildContext context, RemoteCommand command) {
    context.read<RemoteBloc>().add(RemoteCommandIssued(command));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Remote'), centerTitle: true),
      body: BlocListener<RemoteBloc, RemoteState>(
        listener: (context, state) {
          if (state case RemoteError(:final message)) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(message)));
          }
        },
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RemotePowerButton(
                    onPressed: () => _send(context, RemoteCommand.power),
                  ),
                  const SizedBox(height: 32),
                  RemoteVolumeBar(
                    onVolumeUp: () => _send(context, RemoteCommand.volumeUp),
                    onVolumeDown: () =>
                        _send(context, RemoteCommand.volumeDown),
                    onMute: () => _send(context, RemoteCommand.mute),
                  ),
                  const SizedBox(height: 24),
                  RemoteChannelButtons(
                    onChannelUp: () => _send(context, RemoteCommand.channelUp),
                    onChannelDown: () =>
                        _send(context, RemoteCommand.channelDown),
                  ),
                  const SizedBox(height: 24),
                  RemoteDpad(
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
      ),
    );
  }
}
