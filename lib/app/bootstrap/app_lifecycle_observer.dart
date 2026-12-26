import 'dart:async';

import 'package:flutter/material.dart';

import '../../features/remote/presentation/bloc/auto_connect_engine.dart';

/// Forwards app lifecycle to [AutoConnectEngine].
///
/// Kept separate from the router so the router stays a pure routing concern.
/// `inactive` is ignored: pulling the notification shade must not stop anything.
final class AppLifecycleObserver extends StatefulWidget {
  const AppLifecycleObserver({
    super.key,
    required this.engine,
    required this.child,
  });

  final AutoConnectEngine engine;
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
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(widget.engine.onResumed());
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        widget.engine.suspend();
      case AppLifecycleState.inactive:
        break;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
