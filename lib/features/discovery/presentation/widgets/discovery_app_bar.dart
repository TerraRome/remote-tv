import 'package:flutter/material.dart';

final class DiscoveryAppBar extends StatelessWidget
    implements PreferredSizeWidget {
  final VoidCallback onScan;
  final VoidCallback onManual;

  const DiscoveryAppBar({
    super.key,
    required this.onScan,
    required this.onManual,
  });

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: const Text('Discover TVs'),
      actions: [
        IconButton(
          icon: const Icon(Icons.edit_location_alt),
          tooltip: 'Add TV by IP',
          onPressed: onManual,
        ),
        IconButton(
          icon: const Icon(Icons.search),
          tooltip: 'Scan for TVs',
          onPressed: onScan,
        ),
      ],
    );
  }

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);
}
