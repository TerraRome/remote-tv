import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../domain/entities/tv_device.dart';
import '../bloc/discovery_bloc.dart';
import '../bloc/discovery_event.dart';
import '../bloc/discovery_state.dart';
import '../widgets/discovery_app_bar.dart';
import '../widgets/discovery_empty.dart' as empty_widget;
import '../widgets/discovery_error.dart';
import '../widgets/discovery_list.dart';
import '../widgets/discovery_loading.dart';
import '../widgets/manual_ip_dialog.dart';

final class DiscoveryPage extends StatefulWidget {
  const DiscoveryPage({super.key});

  @override
  State<DiscoveryPage> createState() => _DiscoveryPageState();
}

final class _DiscoveryPageState extends State<DiscoveryPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<DiscoveryBloc>().add(const StartDiscovery());
      }
    });
  }

  bool _resolving = false;

  /// One path for a tapped row and a typed address: a saved TV connects, any
  /// other one pairs.
  Future<void> _open(TvDevice device) async {
    if (_resolving) return;
    final bloc = context.read<DiscoveryBloc>();
    setState(() => _resolving = true);
    try {
      final (:saved, device: found) = await bloc.identify(device);
      // The user may have left while we asked the TV.
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
      if (saved == null) {
        context.push('/pair/${found.id}', extra: found);
        return;
      }
      await bloc.use(saved);
      if (mounted) context.go('/remote');
    } finally {
      if (mounted) setState(() => _resolving = false);
    }
  }

  Future<void> _addManually(DiscoveryBloc bloc) async {
    if (_resolving) return;
    final ip = await showManualIpDialog(context);
    if (ip == null || !mounted) return;

    final device = bloc.resolveManualIp(ip);
    if (device == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"$ip" is not a valid IPv4 address')),
      );
      return;
    }
    await _open(device);
  }

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<DiscoveryBloc>();
    return Scaffold(
      appBar: DiscoveryAppBar(
        onScan: () => bloc.add(const StartDiscovery()),
        onManual: () => _addManually(bloc),
      ),
      body: BlocBuilder<DiscoveryBloc, DiscoveryState>(
        builder: (context, state) {
          final rows = bloc.rows(
            state is DiscoveryLoaded ? state.devices : const [],
          );
          final scanning =
              state is DiscoveryLoading ||
              (state is DiscoveryLoaded && state.scanning);
          final status = switch (state) {
            DiscoveryInitial() ||
            DiscoveryEmpty() => const empty_widget.DiscoveryEmpty(),
            DiscoveryLoading() => const DiscoveryLoadingWidget(),
            DiscoveryLoaded() => null,
            DiscoveryError(:final message) => DiscoveryErrorWidget(
              message: message,
              onRetry: () => bloc.add(const RetryDiscovery()),
            ),
          };
          return Column(
            children: [
              if (_resolving || (scanning && rows.isNotEmpty))
                const LinearProgressIndicator(minHeight: 2),
              Expanded(
                child: rows.isEmpty
                    ? status ?? const SizedBox.shrink()
                    : DiscoveryList(
                        rows: rows,
                        onDeviceTap: _open,
                        // The bar above already says "scanning".
                        footer: state is DiscoveryLoading ? null : status,
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
