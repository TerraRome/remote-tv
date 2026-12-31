import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive/hive.dart';
import 'package:remote/core/drivers/android_tv/pairing/certificate_manager.dart';
import 'package:remote/core/storage/storage_service.dart';

/// In-memory Hive box. Like Hive, a put is visible to reads at once.
final class FakeBox implements Box<dynamic> {
  final Map<dynamic, dynamic> data = {};

  /// Writes (put or delete) still allowed before every further one throws.
  int? writesLeft;

  void _write() {
    if (writesLeft == null) return;
    if (writesLeft == 0) throw StateError('disk full');
    writesLeft = writesLeft! - 1;
  }

  @override
  Iterable<dynamic> get keys => data.keys;

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) => data[key] ?? defaultValue;

  @override
  Future<void> put(dynamic key, dynamic value) async {
    _write();
    data[key] = value;
  }

  @override
  Future<void> delete(dynamic key) async {
    _write();
    data.remove(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class FakeSecureStorage implements FlutterSecureStorage {
  final Map<String, String> data = {};
  bool failReads = false;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final key = invocation.namedArguments[#key] as String;
    switch (invocation.memberName) {
      case #read:
        return failReads
            ? Future<String?>.error(StateError('keystore'))
            : Future<String?>.value(data[key]);
      case #write:
        data[key] = invocation.namedArguments[#value] as String;
        return Future<void>.value();
      case #delete:
        data.remove(key);
        return Future<void>.value();
    }
    return super.noSuchMethod(invocation);
  }
}

final class FakeStorage {
  final box = FakeBox();
  final secure = FakeSecureStorage();
  late final storage = StorageService.withBox(box);
  late final certificates = CertificateManager(
    storage: storage,
    secureStorage: secure,
  );
}
