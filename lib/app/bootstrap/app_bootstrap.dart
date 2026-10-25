import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../di/injection.dart';
import '../../core/storage/storage_service.dart';
import '../../features/remote/presentation/bloc/auto_connect_bloc.dart';
import '../router/app_router.dart';
import '../theme/app_theme.dart';
import 'app_lifecycle_observer.dart';

final class AppBootstrap extends StatelessWidget {
  const AppBootstrap({super.key});

  @override
  Widget build(BuildContext context) {
    // One AutoConnectBloc for the whole app: the boot route navigates from it and
    // the lifecycle observer drives it, so they must be the same instance.
    return BlocProvider<AutoConnectBloc>(
      create: (_) => getIt<AutoConnectBloc>(),
      child: AppLifecycleObserver(
        child: MaterialApp.router(
          title: 'Smart TV Remote',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: ThemeMode.system,
          routerConfig: AppRouter.router,
        ),
      ),
    );
  }
}

Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  configureDependencies();
  final storage = getIt<StorageService>();
  await storage.init();
  runApp(const AppBootstrap());
}
