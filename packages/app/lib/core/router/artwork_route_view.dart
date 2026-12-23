import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:art_analyst_shared/shared.dart';
import '../../data/services/open_museum_search_service.dart';
import '../../features/catalog/cubit/catalog_cubit.dart';
import '../../features/catalog/cubit/catalog_state.dart';
import '../../features/analysis/cubit/analysis_cubit.dart';
import '../../features/analysis/views/analysis_view.dart';
import 'app_routes.dart';
import 'catalogue_resume.dart';
import '../../features/account/views/catalogue_continuation_view.dart';
import '../access_catalog.dart';
import '../access_policy.dart';
import '../../features/account/views/education_access_boundary.dart';
import '../first_analysis_gate.dart';

/// Waits for the catalogue before resolving either a clean URL or an old ID.
/// No load effects in GoRoute.builder; no perpetual spinner for missing data.
class ArtworkRouteView extends StatefulWidget {
  final String reference;
  final OpenMuseumSearchService? museumService;
  final FirstAnalysisGate? previewGate;
  // Only the verified educational boundary can construct this inner route.
  final AccessSnapshot? _extendedSession;
  const ArtworkRouteView({super.key, required this.reference, this.museumService,
    this.previewGate}) : _extendedSession = null;

  const ArtworkRouteView._extended({super.key, required this.reference,
    this.museumService, required this.previewGate, required AccessSnapshot session})
    : _extendedSession = session;

  @override
  State<ArtworkRouteView> createState() => _ArtworkRouteViewState();
}

class _ArtworkRouteResult {
  final Artwork? artwork;
  final bool restricted;
  final String? message;
  final Artwork? firstArtwork;
  final bool previewUnavailable;
  final PreviewOutcome? blockedOutcome;
  final bool requiresExtendedAccess;
  final bool fromMuseum;
  const _ArtworkRouteResult({this.artwork, this.restricted = false, this.message,
    this.firstArtwork, this.previewUnavailable = false, this.blockedOutcome,
    this.requiresExtendedAccess = false, this.fromMuseum = false});
}

class _ArtworkRouteViewState extends State<ArtworkRouteView> {
  late Future<_ArtworkRouteResult> _future;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(covariant ArtworkRouteView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reference != widget.reference ||
        oldWidget.previewGate != widget.previewGate ||
        oldWidget._extendedSession != widget._extendedSession) _start();
  }

  void _start() {
    final catalog = context.read<CatalogCubit>();
    final analysis = context.read<AnalysisCubit>();
    final reference = widget.reference;
    final generation = ++_generation;
    // Schedule outside the build that constructed the route.
    _future = Future.microtask(() => _resolve(catalog, analysis, reference, generation));
  }

  bool _current(int generation) {
    if (!mounted || generation != _generation) return false;
    final session = widget._extendedSession;
    if (session == null) return true;
    final gateway = widget.previewGate!.gateway;
    final until = session.activeUntil;
    return session.hasActiveEducationAccess && until != null &&
        until.isAfter(DateTime.now()) && gateway.userId == session.userId &&
        gateway.isAnonymous == session.isAnonymous;
  }

  Future<_ArtworkRouteResult> _resolve(CatalogCubit catalog,
      AnalysisCubit analysis, String reference, int generation) async {
    const unavailable = _ArtworkRouteResult(
      message: 'No encontramos esta obra o su reproducción ya no está disponible.',
    );
    try {
      if (!_current(generation)) return unavailable;
      var state = catalog.state;
      if (state is CatalogInitial || state is CatalogLoading) {
        state = await catalog.stream.firstWhere(
          (event) => event is CatalogLoaded || event is CatalogError,
        ).timeout(const Duration(seconds: 20));
      }
      if (!_current(generation)) return unavailable;
      if (state is! CatalogLoaded) {
        return const _ArtworkRouteResult(message: 'No se pudo cargar el catálogo.');
      }

      Artwork? artwork = AppRoutes.findLocal(state.artworks, reference);
      final fromMuseum = artwork == null;
      ArtworkImage? image;
      final wikiPage = Artwork.wikiPageIdForRoute(reference);
      final gate = widget.previewGate;
      // Check the unfiltered local catalogue first. A shared museum link
      // never starts a remote request or reads the visitor preview until
      // the educational boundary has verified a current entitlement.
      if (gate != null && widget._extendedSession == null && artwork == null &&
          (wikiPage != null || AppRoutes.findLocal(state.remoteArtworks, reference) != null)) {
        return const _ArtworkRouteResult(requiresExtendedAccess: true);
      }
      if (artwork != null) {
        image = state.primaryImages[artwork.id];
      } else if (wikiPage != null) {
        final remoteId = 'live-wiki-$wikiPage';
        artwork = state.findArtworkById(remoteId);
        image = state.findImageById(remoteId);
        if (artwork == null || image == null) {
          final remote = await (widget.museumService ?? OpenMuseumSearchService())
              .fetchWikimediaById(wikiPage);
          if (!_current(generation)) return unavailable;
          for (final item in remote.artworks) {
            if (item.id == remoteId) {
              artwork = item;
              image = remote.images[remoteId];
              break;
            }
          }
        }
      } else {
        // Existing session results only; no new requests to suspended V&A.
        artwork = AppRoutes.findLocal(state.remoteArtworks, reference);
        if (artwork != null) image = state.remoteImages[artwork.id];
      }
      if (!_current(generation) || artwork == null) return unavailable;
      if (image == null || image.semaphoreColor == LicenseSemaphore.red ||
          !image.canDisplayDirectly) {
        return _ArtworkRouteResult(artwork: artwork, restricted: true,
          message: 'La reproducción de esta obra no está disponible en Analiza.');
      }
      final canonical = AppRoutes.artwork(artwork);
      final isWikiAlias = wikiPage != null &&
          (reference == 'obra--wiki-$wikiPage' || reference.startsWith('live-wiki-'));
      // A Wikimedia suffix remains resolvable even if its title changes.
      // Normalize legacy placeholders and local IDs, not old readable links.
      if ((wikiPage == null || isWikiAlias) &&
          canonical != AppRoutes.artworkReference(reference)) {
        final uri = GoRouterState.of(context).uri;
        final target = Uri.parse(canonical);
        context.replace(uri.replace(pathSegments: ['', ...target.pathSegments]).toString());
        return unavailable;
      }

      if (gate != null) {
        final classified = const AccessCatalog().classify(state, artwork, image);
        if (classified.scope == AnalysisScope.extended) {
          final session = widget._extendedSession;
          // FirstAnalysisGate is for the free catalogue only. The remote
          // reproduction has its own verified session and license decision.
          if (session == null || !_current(generation) ||
              gate.policy.decide(session, AccessFeature.analyzeArtwork,
                artwork: classified) != AccessDecision.allowed) return unavailable;
        } else {
          final preview = await gate.check(classified,
              isCurrent: () => _current(generation) &&
                  ModalRoute.of(context)?.isCurrent != false);
          if (!_current(generation)) return unavailable;
          if (preview.outcome == PreviewOutcome.secondArtwork) {
            final first = state.artworks.where((a) => a.id == preview.firstArtworkId);
            final firstArtwork = first.length == 1 ? first.single : null;
            return _ArtworkRouteResult(
              artwork: artwork,
              blockedOutcome: PreviewOutcome.secondArtwork,
              firstArtwork: firstArtwork,
            );
          }
          if (preview.outcome == PreviewOutcome.confirmEmail ||
              preview.outcome == PreviewOutcome.studentCodeRequired) {
            return _ArtworkRouteResult(artwork: artwork,
              blockedOutcome: preview.outcome,
              message: preview.outcome == PreviewOutcome.confirmEmail
                  ? 'Verifica tu correo para continuar analizando las obras del catálogo.'
                  : 'Tu acceso estudiantil necesita un código vigente.');
          }
          if (preview.outcome == PreviewOutcome.unavailable) {
            return const _ArtworkRouteResult(
              message: 'No pudimos comprobar el acceso. Revisa tu conexión y el almacenamiento del navegador.',
              previewUnavailable: true,
            );
          }
        }
      }

      // Reuse the same analysis only when returning to the same mounted
      // route. This load runs once per route (not on each widget rebuild).
      if (!_current(generation)) return unavailable;
      await analysis.loadArtworkAnalysis(artwork, image);
      if (!_current(generation)) return unavailable;
      return _ArtworkRouteResult(artwork: artwork, fromMuseum: fromMuseum);
    } catch (_) {
      return const _ArtworkRouteResult(
        message: 'No se pudo abrir la obra. Verifica tu conexión o vuelve al catálogo.',
      );
    }
  }

  /// The resolved artwork source, not mutable section flags or URL history,
  /// determines the return destination. Keep the cached query and results.
  void _backFromAnalysis(_ArtworkRouteResult result) {
    if (result.fromMuseum) {
      if (widget.previewGate != null) {
        context.go('${AppRoutes.catalog}?seccion=museos');
        return;
      }
      context.read<CatalogCubit>().setMuseumSearchMode(true);
    }
    context.go(AppRoutes.catalog);
  }

  void _backToCatalogue(_ArtworkRouteResult? result) {
    final catalog = context.read<CatalogCubit>();
    final state = catalog.state;
    if (result?.restricted == true && state is CatalogLoaded &&
        state.restrictedArtworks.any((a) => a.id == result?.artwork?.id)) {
      if (widget.previewGate != null) {
        context.go('${AppRoutes.catalog}?seccion=obras-maestras');
        return;
      }
      catalog.showRestrictedArtworks();
    } else {
      catalog.setMuseumSearchMode(false);
      catalog.resetFilters();
    }
    context.go(AppRoutes.catalog);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_ArtworkRouteResult>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final result = snapshot.data;
        if (result?.requiresExtendedAccess == true) {
          final gate = widget.previewGate!;
          return EducationAccessBoundary(
            gateway: gate.gateway,
            builder: (context, session, retry) {
              if (gate.policy.decide(session, AccessFeature.openMuseums) ==
                  AccessDecision.allowed) {
                return ArtworkRouteView._extended(
                  key: ValueKey(widget.reference),
                  reference: widget.reference,
                  museumService: widget.museumService,
                  previewGate: gate,
                  session: session,
                );
              }
              return EducationLockedView(
                title: 'Análisis de obras de museos',
                feature: AccessFeature.openMuseums,
                snapshot: session,
                gateway: gate.gateway,
                retry: retry,
                onCatalogue: () => _backToCatalogue(result),
              );
            },
          );
        }
        if (result != null && result.blockedOutcome == PreviewOutcome.secondArtwork &&
            result.artwork != null) {
          final first = result.firstArtwork;
          return CatalogueContinuationView(
            artworkId: result.artwork!.id,
            onFirst: first == null ? null :
                () => context.go(AppRoutes.artwork(first)),
            onCatalogue: () => _backToCatalogue(result),
            onRetry: () => setState(_start),
          );
        }
        if (result != null && result.artwork != null && !result.restricted &&
            result.message == null && result.blockedOutcome == null) {
          return AnalysisView(
            key: ValueKey(result.artwork!.id),
            artworkId: result.artwork!.id,
            onBack: () => _backFromAnalysis(result),
          );
        }
        return Center(child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(result?.restricted == true ? Icons.image_not_supported_outlined
                : Icons.search_off_rounded, size: 40),
            const SizedBox(height: 16),
            if (result?.artwork != null)
              Text(result!.artwork!.title, textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(result?.message ?? 'No se pudo abrir la obra.',
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            if (result?.blockedOutcome == PreviewOutcome.confirmEmail) ...[
              FilledButton(
                onPressed: () => context.go(
                  CatalogueResume.account(result!.artwork!.id)),
                child: const Text('Ir a Cuenta'),
              ),
              const SizedBox(height: 8),
            ],
            if (result?.blockedOutcome == PreviewOutcome.studentCodeRequired) ...[
              FilledButton(
                onPressed: () => context.go(AppRoutes.account),
                child: const Text('Acceso estudiante desde Cuenta'),
              ),
              const SizedBox(height: 8),
            ],
            if (result?.previewUnavailable == true) ...[
              OutlinedButton.icon(
                onPressed: () => setState(_start),
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
              const SizedBox(height: 8),
            ],
            FilledButton(
              onPressed: () => _backToCatalogue(result),
              child: const Text('Volver al catálogo'),
            ),
          ]),
        ));
      },
    );
  }
}
