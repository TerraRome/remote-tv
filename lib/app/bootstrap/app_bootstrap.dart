import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../di/injection.dart';
import '../../core/storage/storage_service.dart';
import '../../features/remote/data/saved_tv_migration.dart';
import '../../features/remote/presentation/bloc/auto_connect_engine.dart';
import '../router/app_router.dart';
import '../theme/app_theme.dart';
import 'app_lifecycle_observer.dart';

final class AppBootstrap extends StatefulWidget {
  const AppBootstrap({super.key});

  @override
  State<AppBootstrap> createState() => _AppBootstrapState();
}

final class _AppBootstrapState extends State<AppBootstrap> {
  final GoRouter _router = AppRouter.create();

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppLifecycleObserver(
      engine: getIt<AutoConnectEngine>(),
      child: MaterialApp.router(
        title: 'Smart TV Remote',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: ThemeMode.system,
        routerConfig: _router,
      ),
    );
  }
}

Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  configureDependencies();
  await getIt<StorageService>().init();
  await getIt<SavedTvMigration>().run();
  // Not awaited: the remote shows "Menyambungkan..." while it connects.
  getIt<AutoConnectEngine>().start();
  runApp(const AppBootstrap());
}
