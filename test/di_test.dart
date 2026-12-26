import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:remote/core/storage/storage_service.dart';
import 'package:remote/di/injection.dart';
import 'package:remote/features/discovery/presentation/bloc/discovery_bloc.dart';
import 'package:remote/features/pairing/presentation/bloc/pairing_bloc.dart';
import 'package:remote/features/remote/data/saved_tv_migration.dart';
import 'package:remote/features/remote/presentation/bloc/auto_connect_engine.dart';
import 'package:remote/features/remote/presentation/bloc/remote_bloc.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('everything the app asks the container for resolves', () async {
    final dir = await Directory.systemTemp.createTemp('di_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path,
        );
    addTearDown(() async {
      await getIt.reset();
      await Hive.close();
      await dir.delete(recursive: true);
    });

    configureDependencies();
    await getIt<StorageService>().init();
    await getIt<SavedTvMigration>().run();

    getIt<AutoConnectEngine>().start();
    await getIt<DiscoveryBloc>().close();
    await getIt<PairingBloc>().close();
    await getIt<RemoteBloc>().close();
  });
}
