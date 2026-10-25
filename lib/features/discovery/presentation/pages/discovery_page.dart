import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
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

  /// Manual IP path: validate, then jump straight to pairing. Nothing to scan,
  /// so the list is not touched.
  Future<void> _addManually(DiscoveryBloc bloc) async {
    final ip = await showManualIpDialog(context);
    if (ip == null || !mounted) return;

    final device = bloc.resolveManualIp(ip);
    if (device == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"$ip" is not a valid IPv4 address')),
      );
      return;
    }
    if (!mounted) return;
    context.push('/pair/${device.id}', extra: device);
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
          return switch (state) {
            DiscoveryInitial() => const empty_widget.DiscoveryEmpty(),
            DiscoveryLoading() => const DiscoveryLoadingWidget(),
            DiscoveryEmpty() => const empty_widget.DiscoveryEmpty(),
            DiscoveryLoaded(:final devices) => DiscoveryList(
              devices: devices,
              onDeviceTap: (device) {
                context.push('/pair/${device.id}', extra: device);
              },
            ),
            DiscoveryError(:final message) => DiscoveryErrorWidget(
              message: message,
              onRetry: () => bloc.add(const RetryDiscovery()),
            ),
          };
        },
      ),
    );
  }
}
