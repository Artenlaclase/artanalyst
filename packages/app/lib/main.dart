import 'package:flutter/material.dart';
import 'core/backend/backend_config.dart';
import 'core/backend/backend_diagnostics.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:art_analyst_app/core/theme/app_theme.dart';
import 'package:art_analyst_app/core/router/app_router.dart';
import 'package:art_analyst_app/core/router/url_strategy.dart';
import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_cubit.dart';
import 'package:art_analyst_app/features/analysis/cubit/analysis_cubit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  configureUrlStrategy();
  final repository = ArtworkRepository();

  runApp(ArtAnalystApp(
    repository: repository,
    backendConfig: BackendConfig.fromEnvironment(),
  ));
}

class ArtAnalystApp extends StatelessWidget {
  final ArtworkRepository repository;

  final BackendConfig backendConfig;

  const ArtAnalystApp({
    super.key,
    required this.repository,
    this.backendConfig = const BackendConfig.disabled(),
  });

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<CatalogCubit>(
          create: (_) => CatalogCubit(repository: repository)..loadCatalog(),
        ),
        BlocProvider<AnalysisCubit>(
          create: (_) => AnalysisCubit(repository: repository),
        ),
      ],
      child: MaterialApp.router(
        title: 'Artanalist: Herramienta de Análisis de Obras',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.system,
        routerConfig: AppRouter.createRouter(),
        builder: (context, child) => BackendDiagnostics(
          config: backendConfig,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }
}
