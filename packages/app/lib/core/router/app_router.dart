import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:art_analyst_app/features/catalog/views/catalog_view.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_cubit.dart';
import 'package:art_analyst_app/features/guide/views/license_guide_view.dart';
import 'package:art_analyst_app/features/study/views/study_view.dart';
import 'package:art_analyst_app/features/session/views/self_portraits_session_view.dart';
import 'package:art_analyst_app/features/welcome/views/welcome_view.dart';
import 'package:art_analyst_app/core/widgets/app_logo.dart';
import '../../features/account/data/account_gateway.dart';
import '../../features/account/views/account_view.dart';
import '../../features/account/data/teacher_access_gateway.dart';
import '../../features/account/views/teacher_access_view.dart';
import '../../features/account/data/patron_gateway.dart';
import '../../features/account/views/patron_view.dart';
import '../../features/account/views/patron_session_boundary.dart';
import 'app_routes.dart';
import 'catalogue_resume.dart';
import 'artwork_route_view.dart';
import '../first_analysis_gate.dart';
import '../first_analysis_store_stub.dart'
    if (dart.library.js_interop) '../first_analysis_store_web.dart' as preview_storage;
import '../../features/account/data/access_resolver.dart';
import '../../features/account/views/education_access_boundary.dart';
import '../access_policy.dart';

class AppRouter {
  static GoRouter createRouter({String? initialLocation, AccountGateway? accountGateway}) {
    final teacherAccess = accountGateway is TeacherAccessGateway
        ? accountGateway as TeacherAccessGateway : null;
    final patronAccess = accountGateway is PatronGateway
        ? accountGateway as PatronGateway : null;
    // Only the configured account environment uses the guest preview gate.
    // Unconfigured/offline legacy demos preserve their existing navigation.
    final educationGateway = accountGateway is AccessReadGateway
        ? accountGateway as AccessReadGateway : null;
    final previewGate = educationGateway == null ? null
        : FirstAnalysisGate(educationGateway,
            preview_storage.createFirstAnalysisStore());
    final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');
    final shellNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'shell');
    return GoRouter(
      navigatorKey: rootNavigatorKey,
      initialLocation: initialLocation ?? '/',
      overridePlatformDefaultLocation: initialLocation != null,
      redirect: (context, state) => AppRoutes.redirect(state.uri),
      errorBuilder: (context, state) => Scaffold(
        body: Center(child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('No encontramos esta página.', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => context.go(AppRoutes.catalog),
              child: const Text('Volver al catálogo'),
            ),
          ]),
        )),
      ),
      routes: [
        GoRoute(path: '/', builder: (context, state) => PatronHeaderScope(
          gateway: patronAccess, child: WelcomeView(educationGateway: educationGateway),
        )),
        // Explicit aliases ensure that existing internal links and bookmarks
        // still participate in GoRouter's normal redirect processing.
        for (final legacy in [
          '/catalog', '/study', '/session/self-portraits', '/licenses-guide',
          '/artwork/:id',
        ])
          GoRoute(path: legacy, redirect: (context, state) => AppRoutes.redirect(state.uri)),
        ShellRoute(
          navigatorKey: shellNavigatorKey,
          builder: (context, state, child) => PatronHeaderScope(
            gateway: patronAccess,
            child: ScaffoldWithNavigation(hasAccount: accountGateway != null, child: child),
          ),
          routes: [
            if (accountGateway != null)
              GoRoute(
                path: AppRoutes.account,
                builder: (context, state) {
                  final artworkId = CatalogueResume.fromUri(state.uri);
                  return AccountView(
                    key: ValueKey(artworkId == null
                        ? AppRoutes.account : state.uri.toString()),
                    gateway: accountGateway,
                    teacherAccess: teacherAccess,
                    resumeArtworkId: artworkId,
                    registerInitially: artworkId != null &&
                        state.uri.queryParameters['modo'] == 'registro',
                  );
                },
              ),
            if (patronAccess != null)
              GoRoute(path: AppRoutes.patrons,
                builder: (context, state) => PatronView(gateway: patronAccess)),
            if (teacherAccess != null) ...[
              GoRoute(path: AppRoutes.studentAccess,
                builder: (context, state) => TeacherAccessView(gateway: teacherAccess)),
              GoRoute(path: AppRoutes.teacherCodes,
                builder: (context, state) => TeacherAccessView(gateway: teacherAccess, ownerMode: true)),
            ],
            GoRoute(
              path: AppRoutes.catalog,
              builder: (context, state) => CatalogView(
                key: ValueKey(state.uri.toString()),
                educationGateway: educationGateway,
                museumRequested: state.uri.queryParameters['seccion'] == 'museos',
                masterpiecesRequested: state.uri.queryParameters['seccion'] == 'obras-maestras',
              ),
            ),
            GoRoute(
              path: '/obra/:slug',
              builder: (context, state) {
                final reference = state.pathParameters['slug']!;
                return ArtworkRouteView(key: ValueKey(reference), reference: reference,
                    previewGate: previewGate);
              },
            ),
            GoRoute(
              path: AppRoutes.study,
              builder: (context, state) {
                final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '0') ?? 0;
                return EducationalAreaGate(
                  key: ValueKey(state.uri.toString()),
                  gateway: educationGateway,
                  feature: AccessFeature.study,
                  title: 'Herramientas de estudio',
                  content: (_) => StudyView(initialTab: tab),
                );
              },
            ),
            GoRoute(
              path: AppRoutes.portraits,
              builder: (context, state) {
                final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '0') ?? 0;
                return EducationalAreaGate(
                  key: ValueKey(state.uri.toString()),
                  gateway: educationGateway,
                  feature: AccessFeature.portraitSession,
                  title: 'Autorretratos',
                  content: (_) => SelfPortraitsSessionView(initialTab: tab),
                );
              },
            ),
            GoRoute(
              path: AppRoutes.licenses,
              builder: (context, state) => const LicenseGuideView(),
            ),
          ],
        ),
      ],
    );
  }
}

/// Adaptive shell: NavigationRail on Desktop/Web (>700px), NavigationBar on Mobile
class ScaffoldWithNavigation extends StatelessWidget {
  final Widget child;

  final bool hasAccount;

  const ScaffoldWithNavigation({super.key, required this.child, this.hasAccount = false});

  int _calculateSelectedIndex(BuildContext context) {
    final location = GoRouterState.of(context).uri.path;
    if (location.startsWith(AppRoutes.portraits)) return 1;
    if (location.startsWith(AppRoutes.study)) return 2;
    if (location.startsWith(AppRoutes.licenses)) return 2;
    if (hasAccount && const [
      AppRoutes.account, AppRoutes.patrons,
      AppRoutes.studentAccess, AppRoutes.teacherCodes,
    ].contains(location)) return 3;
    if (location.startsWith(AppRoutes.catalog) || location.startsWith('/obra/')) return 0;
    return 0;
  }

  void _onItemTapped(int index, BuildContext context) {
    switch (index) {
      case 0:
        context.read<CatalogCubit>().filterBySemaphore(null);
        context.read<CatalogCubit>().search('');
        context.go(AppRoutes.catalog);
        break;
      case 1:
        context.go(AppRoutes.portraits);
        break;
      case 2:
        context.go(AppRoutes.study);
        break;
      case 3:
        if (hasAccount) context.go(AppRoutes.account);
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 700;
        final selectedIndex = _calculateSelectedIndex(context);

        if (isDesktop) {
          return Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  selectedIndex: selectedIndex,
                  onDestinationSelected: (index) => _onItemTapped(index, context),
                  labelType: NavigationRailLabelType.all,
                  leading: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
                    child: Tooltip(
                      message: 'Volver a la pantalla de inicio',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(36),
                        onTap: () => context.go('/'),
                        child: const AppLogo(size: 60),
                      ),
                    ),
                  ),
                  trailing: const Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: EdgeInsets.only(bottom: 16, left: 6, right: 6),
                        child: ArtenlaclaseLinkButton(
                          width: 82,
                          padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                        ),
                      ),
                    ),
                  ),
                  destinations: [
                    const NavigationRailDestination(
                      icon: Icon(Icons.grid_view_rounded),
                      selectedIcon: Icon(Icons.grid_view_sharp),
                      label: Text('Catálogo'),
                    ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.face_retouching_natural_rounded),
                      selectedIcon: Icon(Icons.portrait_rounded),
                      label: Text('Autorretratos'),
                    ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.auto_stories_outlined),
                      selectedIcon: Icon(Icons.auto_stories_rounded),
                      label: Text('Estudio'),
                    ),
                    if (hasAccount)
                      const NavigationRailDestination(
                        icon: Icon(Icons.person_outline),
                        selectedIcon: Icon(Icons.person),
                        label: Text('Cuenta'),
                      ),
                  ],
                ),
                const VerticalDivider(thickness: 1, width: 1),
                Expanded(child: child),
              ],
            ),
          );
        }

        return Scaffold(
          body: child,
          bottomNavigationBar: NavigationBar(
            selectedIndex: selectedIndex,
            onDestinationSelected: (index) => _onItemTapped(index, context),
            labelBehavior: MediaQuery.textScalerOf(context).scale(14) > 19
                ? NavigationDestinationLabelBehavior.onlyShowSelected
                : NavigationDestinationLabelBehavior.alwaysShow,
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.grid_view_rounded),
                label: 'Catálogo',
              ),
              const NavigationDestination(
                icon: Icon(Icons.face_retouching_natural_rounded),
                label: 'Autorretratos',
              ),
              const NavigationDestination(
                icon: Icon(Icons.auto_stories_outlined),
                selectedIcon: Icon(Icons.auto_stories_rounded),
                label: 'Estudio',
              ),
              if (hasAccount)
                const NavigationDestination(
                  icon: Icon(Icons.person_outline),
                  selectedIcon: Icon(Icons.person),
                  label: 'Cuenta',
                ),
            ],
          ),
        );
      },
    );
  }
}
