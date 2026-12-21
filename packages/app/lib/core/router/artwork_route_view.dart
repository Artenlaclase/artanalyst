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

/// Waits for the catalogue before resolving either a clean URL or an old ID.
/// No load effects in GoRoute.builder; no perpetual spinner for missing data.
class ArtworkRouteView extends StatefulWidget {
  final String reference;
  final OpenMuseumSearchService? museumService;
  const ArtworkRouteView({super.key, required this.reference, this.museumService});

  @override
  State<ArtworkRouteView> createState() => _ArtworkRouteViewState();
}

class _ArtworkRouteResult {
  final Artwork? artwork;
  final bool restricted;
  final String? message;
  const _ArtworkRouteResult({this.artwork, this.restricted = false, this.message});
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
    if (oldWidget.reference != widget.reference) _start();
  }

  void _start() {
    final catalog = context.read<CatalogCubit>();
    final analysis = context.read<AnalysisCubit>();
    final reference = widget.reference;
    final generation = ++_generation;
    // Schedule outside the build that constructed the route.
    _future = Future.microtask(() => _resolve(catalog, analysis, reference, generation));
  }

  bool _current(int generation) => mounted && generation == _generation;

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
      ArtworkImage? image;
      final wikiPage = Artwork.wikiPageIdForRoute(reference);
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

      // Reuse the same analysis only when returning to the same mounted
      // route. This load runs once per route (not on each widget rebuild).
      await analysis.loadArtworkAnalysis(artwork, image);
      return _ArtworkRouteResult(artwork: artwork);
    } catch (_) {
      return const _ArtworkRouteResult(
        message: 'No se pudo abrir la obra. Verifica tu conexión o vuelve al catálogo.',
      );
    }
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
        if (result != null && result.artwork != null && !result.restricted &&
            result.message == null) {
          return AnalysisView(key: ValueKey(result.artwork!.id), artworkId: result.artwork!.id);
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
            FilledButton(
              onPressed: () {
                final catalog = context.read<CatalogCubit>();
                // Only catalogue red records have an educational section.
                final state = catalog.state;
                if (result?.restricted == true && state is CatalogLoaded &&
                    state.restrictedArtworks.any((a) => a.id == result?.artwork?.id)) {
                  catalog.showRestrictedArtworks();
                } else {
                  catalog.setMuseumSearchMode(false);
                  catalog.resetFilters();
                }
                context.go(AppRoutes.catalog);
              },
              child: const Text('Volver al catálogo'),
            ),
          ]),
        ));
      },
    );
  }
}
