import 'package:flutter/material.dart';
import 'core/backend/backend_config.dart';
import 'features/account/data/account_gateway.dart';
import 'core/backend/backend_diagnostics.dart';
import 'core/router/app_routes.dart';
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
  final config = BackendConfig.fromEnvironment();
  final accountGateway = config.status == BackendConfigStatus.ready
      ? SupabaseAccountGateway(config)
      : null;

  runApp(ArtAnalystApp(
    repository: repository,
    backendConfig: config,
    accountGateway: accountGateway,
  ));
}

class ArtAnalystApp extends StatelessWidget {
  final ArtworkRepository repository;

  final BackendConfig backendConfig;
  final AccountGateway? accountGateway;

  const ArtAnalystApp({
    super.key,
    required this.repository,
    this.backendConfig = const BackendConfig.disabled(),
    this.accountGateway,
  });

  @override
  Widget build(BuildContext context) {
    final router = AppRouter.createRouter(accountGateway: accountGateway);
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
        routerConfig: router,
        builder: (context, child) => BackendDiagnostics(
          config: backendConfig,
          onOpenAccount: accountGateway == null ? null : () => router.go(AppRoutes.account),
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }
}
