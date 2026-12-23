import 'package:art_analyst_app/features/account/views/patron_session_boundary.dart';
import 'package:flutter/material.dart';
import '../../../core/access_policy.dart';
import '../../account/data/access_resolver.dart';
import '../../account/views/education_access_boundary.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:art_analyst_app/core/router/app_routes.dart';
import '../cubit/catalog_cubit.dart';
import '../cubit/catalog_state.dart';
import 'widgets/artwork_card.dart';
import 'widgets/catalog_discovery_controls.dart';
import 'widgets/open_museum_explorer.dart';
import 'widgets/restricted_artworks_view.dart';
import 'package:art_analyst_app/core/widgets/app_logo.dart';

class CatalogView extends StatelessWidget {
  final AccessReadGateway? educationGateway;
  final bool museumRequested;
  final bool masterpiecesRequested;
  const CatalogView({super.key, this.educationGateway, this.museumRequested = false,
    this.masterpiecesRequested = false});

  @override
  Widget build(BuildContext context) {
    final reader = educationGateway;
    if (reader == null) return _build(context, null, () {});
    return EducationAccessBoundary(
      gateway: reader,
      builder: (context, snapshot, retry) => _build(context, snapshot, retry),
    );
  }

  Widget _build(BuildContext context, AccessSnapshot? snapshot, VoidCallback retry) {
    final configured = educationGateway != null;
    final museumsLocked = snapshot != null &&
        educationPolicy.decide(snapshot, AccessFeature.openMuseums) != AccessDecision.allowed;
    final masterpiecesLocked = snapshot != null &&
        educationPolicy.decide(snapshot, AccessFeature.masterpieces) != AccessDecision.allowed;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 700;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        titleSpacing: isMobile ? 12 : 16,
        title: Row(
          children: [
            Tooltip(
              message: 'Volver a la pantalla de inicio',
              child: InkWell(
                borderRadius: BorderRadius.circular(28),
                onTap: () => context.go('/'),
                child: AppLogo(size: isMobile ? 40 : 48),
              ),
            ),
            SizedBox(width: isMobile ? 8 : 10),
            Expanded(
              child: isMobile
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'ANALIZA',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15.5,
                            height: 1.1,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          'Arte en la Clase',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                            color: isDark ? Colors.white70 : Colors.black54,
                            height: 1.2,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    )
                  : const Text(
                      'ANALIZA Arte en la Clase',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 19,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
            ),
          ],
        ),
        actions: [
          const PatronHeaderAction(),
          const SizedBox(width: 8),
        ],
      ),
      body: BlocBuilder<CatalogCubit, CatalogState>(
        builder: (context, state) {
          if (state is CatalogLoading || state is CatalogInitial) {
            return const Center(child: CircularProgressIndicator());
          }

          if (state is CatalogError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 48, color: Colors.red),
                  const SizedBox(height: 12),
                  Text(state.message),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => context.read<CatalogCubit>().loadCatalog(),
                    child: const Text('Reintentar'),
                  ),
                ],
              ),
            );
          }

          final current = state as CatalogLoaded;
          // In the configured app, the URL determines the selected section.
          // Retained Cubit selections cannot reopen protected content.
          final loaded = configured
              ? current.copyWith(isMuseumSearchMode: museumRequested,
                  isRestrictedMode: !museumRequested && masterpiecesRequested)
              : current;
          final isMuseumMode = loaded.isMuseumSearchMode;
          final isRestrictedMode = loaded.isRestrictedMode;
          final artworks = loaded.catalogDisplayPage;
          final totalMatching = loaded.catalogDisplayCount;

          return Column(
            children: [
              CatalogSectionSelector(
                loaded: loaded,
                museumsLocked: museumsLocked,
                masterpiecesLocked: masterpiecesLocked,
                onCatalog: () {
                  context.read<CatalogCubit>().setMuseumSearchMode(false);
                  if (configured && (museumRequested || masterpiecesRequested)) {
                    context.go(AppRoutes.catalog);
                  }
                },
                onMuseums: () {
                  if (configured) {
                    context.go('${AppRoutes.catalog}?seccion=museos');
                  } else {
                    context.read<CatalogCubit>().setMuseumSearchMode(true);
                  }
                },
                onRestricted: () {
                  if (configured) {
                    context.go('${AppRoutes.catalog}?seccion=obras-maestras');
                  } else {
                    context.read<CatalogCubit>().showRestrictedArtworks();
                  }
                },
              ),

              if (isRestrictedMode && masterpiecesLocked)
                Expanded(
                  child: EducationLockedView(
                    title: 'Obras maestras',
                    feature: AccessFeature.masterpieces,
                    snapshot: snapshot!,
                    gateway: educationGateway!,
                    retry: retry,
                    onCatalogue: () {
                      context.read<CatalogCubit>().setMuseumSearchMode(false);
                      context.go(AppRoutes.catalog);
                    },
                  ),
                )
              else if (isRestrictedMode)
                Expanded(
                  child: RestrictedArtworksView(
                    artworks: loaded.restrictedArtworks,
                    educationalArtworks: loaded.educationalArtworks,
                  ),
                )
              else if (isMuseumMode && museumsLocked)
                Expanded(
                  child: EducationLockedView(
                    title: 'Museos y colecciones',
                    feature: AccessFeature.openMuseums,
                    snapshot: snapshot!,
                    gateway: educationGateway!,
                    retry: retry,
                    onCatalogue: () {
                      context.read<CatalogCubit>().setMuseumSearchMode(false);
                      context.go(AppRoutes.catalog);
                    },
                  ),
                )
              else if (isMuseumMode)
                Expanded(
                  child: OpenMuseumExplorer(
                    loaded: loaded,
                    onSelectQuery: (query) {
                      context.read<CatalogCubit>().searchOpenMuseums(query);
                    },
                    onOpenArtwork: (id) {
                      final artwork = loaded.findArtworkById(id);
                      context.go(artwork == null ? AppRoutes.artworkById(id)
                          : AppRoutes.artwork(artwork));
                    },
                  ),
                )
              else
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      return NotificationListener<ScrollNotification>(
                        onNotification: (scrollInfo) {
                          // No paginar por el scroll horizontal del buscador,
                          // cambios de tamaño o mientras se escribe.
                          if (scrollInfo.depth == 0 &&
                              scrollInfo.metrics.axis == Axis.vertical &&
                              scrollInfo is ScrollUpdateNotification &&
                              scrollInfo.metrics.extentAfter < 200 &&
                              loaded.hasMoreCatalogDisplay) {
                            context.read<CatalogCubit>().loadMoreArtworks();
                          }
                          return false;
                        },
                        child: ListView(
                          key: const PageStorageKey('ordinary-catalog-results'),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          children: [
                            CatalogDiscoveryControls(loaded: loaded),
                            const SizedBox(height: 12),
                            if (artworks.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 8),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Text(
                                      'No hay obras disponibles en esta selección.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                                    ),
                                    const SizedBox(height: 16),
                                    FilledButton(
                                      onPressed: () => context.read<CatalogCubit>().resetFilters(),
                                      child: const Text('Ver todas las obras'),
                                    ),
                                  ],
                                ),
                              )
                            else
                              GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                gridDelegate: ArtworkCard.gridDelegate(
                                  context,
                                  availableWidth: constraints.maxWidth - 32,
                                  artworks: artworks,
                                ),
                                itemCount: artworks.length,
                                itemBuilder: (context, index) {
                                  final artwork = artworks[index];
                                  return ArtworkCard(
                                    artwork: artwork,
                                    image: loaded.primaryImages[artwork.id],
                                    onTap: () => context.go(AppRoutes.artwork(artwork)),
                                  );
                                },
                              ),
                            if (loaded.hasMoreCatalogDisplay) ...[
                              const SizedBox(height: 20),
                              Center(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                                  ),
                                  onPressed: () => context.read<CatalogCubit>().loadMoreArtworks(),
                                  icon: const Icon(Icons.expand_more_rounded),
                                  label: Text(
                                    'Cargar más obras (${totalMatching - artworks.length} restantes)',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 30),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
