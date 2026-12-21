import 'package:flutter/material.dart';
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
  const CatalogView({super.key});

  @override
  Widget build(BuildContext context) {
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
                          'Artanalist:',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15.5,
                            height: 1.1,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          'Herramienta de Análisis de Obras',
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
                      'Artanalist: Herramienta de Análisis de Obras',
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
        actions: isMobile
            ? const [
                Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: Center(child: ArtenlaclaseLinkButton(width: 70)),
                ),
              ]
            : [
                IconButton(
                  tooltip: 'Sesión: 20 Autorretratos en Dominio Público',
                  icon: const Icon(Icons.face_retouching_natural_rounded),
                  onPressed: () => context.go(AppRoutes.portraits),
                ),
                IconButton(
                  tooltip: 'Guía Metodológica y Estudio de Arte',
                  icon: const Icon(Icons.auto_stories_rounded),
                  onPressed: () => context.go(AppRoutes.study),
                ),
                IconButton(
                  tooltip: 'Guía de Licencias y Derechos',
                  icon: const Icon(Icons.help_outline_rounded),
                  onPressed: () => context.go(AppRoutes.licenses),
                ),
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

          final loaded = state as CatalogLoaded;
          final isMuseumMode = loaded.isMuseumSearchMode;
          final isRestrictedMode = loaded.isRestrictedMode;
          final artworks = loaded.catalogDisplayPage;
          final totalMatching = loaded.catalogDisplayCount;

          return Column(
            children: [
              CatalogSectionSelector(
                loaded: loaded,
                onCatalog: () => context.read<CatalogCubit>().setMuseumSearchMode(false),
                onMuseums: () => context.read<CatalogCubit>().setMuseumSearchMode(true),
                onRestricted: () => context.read<CatalogCubit>().showRestrictedArtworks(),
              ),

              if (isRestrictedMode)
                Expanded(
                  child: RestrictedArtworksView(
                    artworks: loaded.restrictedArtworks,
                    educationalArtworks: loaded.educationalArtworks,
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
