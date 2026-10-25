import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../features/remote/presentation/bloc/auto_connect_bloc.dart';

/// Forwards app lifecycle to [AutoConnectBloc].
///
/// Kept separate from the router so the router stays a pure routing concern.
/// Only `resumed` triggers work; `paused`/`hidden`/`detached` stop the reconnect
/// loop so nothing keeps retrying while the app is in the background.
final class AppLifecycleObserver extends StatefulWidget {
  const AppLifecycleObserver({super.key, required this.child});

  final Widget child;

  @override
  State<AppLifecycleObserver> createState() => _AppLifecycleObserverState();
}

final class _AppLifecycleObserverState extends State<AppLifecycleObserver>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final bloc = context.read<AutoConnectBloc>();
    switch (state) {
      case AppLifecycleState.resumed:
        bloc.onResumed();
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
      case AppLifecycleState.inactive:
        bloc.onPaused();
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
