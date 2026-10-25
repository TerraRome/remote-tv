import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../di/injection.dart';
import '../../features/discovery/presentation/bloc/discovery_bloc.dart';
import '../../features/discovery/presentation/pages/discovery_page.dart';
import '../../features/discovery/domain/entities/tv_device.dart';
import '../../features/pairing/presentation/bloc/pairing_bloc.dart';
import '../../features/pairing/presentation/pages/pairing_page.dart';
import '../../features/remote/presentation/bloc/auto_connect_bloc.dart';
import '../../features/remote/presentation/bloc/auto_connect_state.dart';
import '../../features/remote/presentation/bloc/remote_bloc.dart';
import '../../features/remote/presentation/pages/remote_page.dart';

final class AppRouter {
  AppRouter._();

  /// Guards against re-running auto-connect if the boot route rebuilds.
  static bool _started = false;

  /// Root route: decides between the remote (a TV is remembered) and discovery.
  ///
  /// The decision is made by [AutoConnectBloc], not by inspecting storage here,
  /// so there is exactly one place that knows what "connected" means.
  static final GoRouter router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        name: 'boot',
        // The bloc is provided above MaterialApp so the lifecycle observer and
        // the boot gate share one instance; just kick it off here.
        builder: (context, state) {
          final bloc = context.read<AutoConnectBloc>();
          if (!_started) {
            _started = true;
            bloc.start();
          }
          return const _BootGate();
        },
      ),
      GoRoute(
        path: '/discovery',
        name: 'discovery',
        builder: (context, state) => BlocProvider(
          create: (_) => getIt<DiscoveryBloc>(),
          child: const DiscoveryPage(),
        ),
      ),
      GoRoute(
        path: '/pair/:deviceId',
        name: 'pair',
        builder: (context, state) {
          final device = state.extra as TvDevice;
          return BlocProvider(
            create: (_) => getIt<PairingBloc>(),
            child: PairingPage(device: device),
          );
        },
      ),
      GoRoute(
        path: '/remote/:deviceId',
        name: 'remote',
        builder: (context, state) {
          final device = state.extra as TvDevice;
          return BlocProvider(
            create: (_) => getIt<RemoteBloc>(),
            child: RemotePage(device: device),
          );
        },
      ),
    ],
  );
}

/// Sends the user to the right screen once auto-connect has decided.
final class _BootGate extends StatefulWidget {
  const _BootGate();

  @override
  State<_BootGate> createState() => _BootGateState();
}

final class _BootGateState extends State<_BootGate> {
  bool _navigated = false;

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<AutoConnectBloc, AutoConnectState>(
      listenWhen: (previous, current) => current is! AutoConnectConnecting,
      listener: (context, state) {
        if (_navigated) return;
        switch (state) {
          case AutoConnectNoSavedTv():
            _navigated = true;
            context.go('/discovery');
          case AutoConnectReady(:final tvId, :final tvName, :final host, :final port):
            _navigated = true;
            context.go(
              '/remote/$tvId',
              // A real address: the remote screen reconnects with it.
              extra: TvDevice(
                id: tvId,
                name: tvName,
                ipAddress: host,
                port: port,
                deviceType: 'android_tv',
              ),
            );
          case AutoConnectPairingRequired():
          case AutoConnectFailed():
            // Handled on the boot screen with an explicit action, so the user
            // sees why before being pushed anywhere.
            break;
          case AutoConnectConnecting():
          case AutoConnectRediscovering():
          case AutoConnectReconnecting():
            break;
        }
      },
      builder: (context, state) => switch (state) {
        AutoConnectPairingRequired(:final reason) => _BootMessage(
          icon: Icons.link_off,
          title: 'Perlu pairing ulang',
          message: reason,
          actionLabel: 'Pairing ulang',
          onAction: () => context.go('/discovery'),
        ),
        AutoConnectFailed(:final reason, :final tvNotFound) => _BootMessage(
          icon: tvNotFound ? Icons.wifi_off : Icons.error_outline,
          title: tvNotFound ? 'TV tidak ditemukan' : 'Gagal menyambung',
          message: reason,
          actionLabel: 'Coba lagi',
          onAction: () => context.read<AutoConnectBloc>().retry(),
          secondaryLabel: 'Ganti TV',
          onSecondary: () => context.go('/discovery'),
        ),
        _ => const _BootLoading(),
      },
    );
  }
}

final class _BootLoading extends StatelessWidget {
  const _BootLoading();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Menyambungkan...'),
          ],
        ),
      ),
    );
  }
}

final class _BootMessage extends StatelessWidget {
  const _BootMessage({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 56, color: theme.colorScheme.error),
              const SizedBox(height: 16),
              Text(title, style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 24),
              FilledButton(onPressed: onAction, child: Text(actionLabel)),
              if (secondaryLabel != null) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: onSecondary,
                  child: Text(secondaryLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
