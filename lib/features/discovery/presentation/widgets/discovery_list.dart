import 'package:flutter/material.dart';
import '../../domain/entities/tv_device.dart';
import '../bloc/discovery_bloc.dart';
import 'discovery_tile.dart';

final class DiscoveryList extends StatelessWidget {
  final List<TvRow> rows;
  final void Function(TvDevice device)? onDeviceTap;

  /// Shown under the rows (nothing found, scan failed).
  final Widget? footer;

  const DiscoveryList({
    super.key,
    required this.rows,
    this.onDeviceTap,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        for (final (:device, :saved) in rows)
          DiscoveryTile(
            device: device,
            saved: saved,
            onTap: onDeviceTap != null ? () => onDeviceTap!(device) : null,
          ),
        ?footer,
      ],
    );
  }
}
