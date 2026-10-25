import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../discovery/domain/entities/tv_device.dart';
import '../bloc/pairing_bloc.dart';
import '../bloc/pairing_event.dart';
import '../bloc/pairing_state.dart';
import '../../../remote/presentation/bloc/auto_connect_bloc.dart';
import '../widgets/pairing_code_entry.dart';
import '../widgets/pairing_error.dart';
import '../widgets/pairing_loading.dart';
import '../widgets/pairing_success.dart';

final class PairingPage extends StatelessWidget {
  final TvDevice device;
  const PairingPage({super.key, required this.device});

  @override
  Widget build(BuildContext context) {
    return _PairingView(device: device);
  }
}

final class _PairingView extends StatefulWidget {
  final TvDevice device;
  const _PairingView({required this.device});

  @override
  State<_PairingView> createState() => _PairingViewState();
}

final class _PairingViewState extends State<_PairingView> {
  @override
  void initState() {
    super.initState();
    context.read<PairingBloc>().add(InitiatePairing(widget.device));
  }

  void _restart() {
    final bloc = context.read<PairingBloc>();
    bloc.add(const CancelPairing());
    bloc.add(InitiatePairing(widget.device));
  }

  void _cancel() {
    context.read<PairingBloc>().add(const CancelPairing());
    if (context.canPop()) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pair TV')),
      body: BlocConsumer<PairingBloc, PairingState>(
        listener: (context, state) {
          if (state is PairingSuccess) {
            // The certificate is stored; let auto-connect pick it up so the
            // remote screen connects with it instead of asking to pair again.
            context.read<AutoConnectBloc>().onPairingCompleted();
            context.go('/remote/${state.device.id}', extra: state.device);
          }
        },
        builder: (context, state) {
          return switch (state) {
            PairingInProgress(:final device) => PairingLoading(
              deviceName: device.name,
            ),
            PairingAwaitingPin() => PairingCodeEntry(
              // Rebuild the field whenever a fresh session starts.
              key: ValueKey(state.sessionId),
              deviceName: state.device.name,
              expiresAt: state.expiresAt,
              onSubmit: (code) =>
                  context.read<PairingBloc>().add(ConfirmPin(code)),
              onCancel: _cancel,
            ),
            PairingVerifying() => const PairingVerifyingView(),
            PairingSuccess() => const PairingSuccessView(),
            PairingError(:final message, :final codeRejected) =>
              PairingErrorView(
                message: message,
                codeRejected: codeRejected,
                onRetry: _restart,
              ),
            PairingIdle() => PairingLoading(deviceName: widget.device.name),
          };
        },
      ),
    );
  }
}
