import 'dart:async';

import 'package:remote/features/remote/domain/entities/saved_tv.dart';
import 'package:remote/features/remote/domain/repositories/remote_link.dart';

/// Behaves like the connection manager: one connection, drops announced later.
final class FakeLink implements RemoteLink {
  /// What one attempt does: return for success, throw for failure.
  Future<void> Function(SavedTv tv) onConnect = (_) async {};

  /// `id@host` of every attempt.
  final attempts = <String>[];
  String? connectedTo;
  bool stale = false;
  var disconnects = 0;
  final _drops = StreamController<void>.broadcast();

  @override
  Future<void> connect(SavedTv tv) async {
    attempts.add('${tv.id}@${tv.host}');
    if (connectedTo != null && connectedTo != tv.id) drop();
    await onConnect(tv);
    connectedTo = tv.id;
  }

  void drop() {
    connectedTo = null;
    _drops.add(null);
  }

  @override
  Future<void> disconnect() async {
    disconnects++;
    drop();
  }

  @override
  Future<void> dropIfStale() async {
    if (stale) drop();
    stale = false;
  }

  @override
  bool get isConnected => connectedTo != null;

  @override
  Stream<void> get drops => _drops.stream;
}
