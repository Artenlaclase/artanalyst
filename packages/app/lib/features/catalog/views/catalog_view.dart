import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../cubit/catalog_cubit.dart';
import '../cubit/catalog_state.dart';
import 'widgets/artwork_card.dart';
import 'widgets/open_museum_explorer.dart';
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
                  onPressed: () => context.go('/session/self-portraits'),
                ),
                IconButton(
                  tooltip: 'Guía Metodológica y Estudio de Arte',
                  icon: const Icon(Icons.auto_stories_rounded),
                  onPressed: () => context.go('/study'),
                ),
                IconButton(
                  tooltip: 'Guía de Licencias y Derechos',
                  icon: const Icon(Icons.help_outline_rounded),
                  onPressed: () => context.go('/licenses-guide'),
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
          final artworks = loaded.pagedArtworks;
          final totalMatching = loaded.totalMatchingCount;

          return Column(
            children: [
              // Selector limpio y visible: Catálogo Curado vs. Museos Abiertos (Dominio Público)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                color: Theme.of(context).cardColor,
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          context.read<CatalogCubit>().setMuseumSearchMode(false);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
                          decoration: BoxDecoration(
                            color: !isMuseumMode
                                ? const Color(0xFF8B4513)
                                : Theme.of(context).colorScheme.surfaceVariant.withOpacity(0.45),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.collections_bookmark_rounded,
                                size: 16,
                                color: !isMuseumMode
                                    ? Colors.white
                                    : Theme.of(context).colorScheme.onSurface.withOpacity(0.75),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'Catálogo (${loaded.artworks.length})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.bold,
                                    color: !isMuseumMode
                                        ? Colors.white
                                        : Theme.of(context).colorScheme.onSurface.withOpacity(0.8),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          context.read<CatalogCubit>().setMuseumSearchMode(true);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
                          decoration: BoxDecoration(
                            color: isMuseumMode
                                ? const Color(0xFF2E7D32)
                                : Theme.of(context).colorScheme.surfaceVariant.withOpacity(0.45),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.museum_rounded,
                                size: 16,
                                color: isMuseumMode
                                    ? Colors.white
                                    : Theme.of(context).colorScheme.onSurface.withOpacity(0.75),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'Museos Abiertos (PD)',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.bold,
                                    color: isMuseumMode
                                        ? Colors.white
                                        : Theme.of(context).colorScheme.onSurface.withOpacity(0.8),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              if (isMuseumMode)
                Expanded(
                  child: OpenMuseumExplorer(
                    loaded: loaded,
                    onSelectQuery: (query) {
                      context.read<CatalogCubit>().searchOpenMuseums(query);
                    },
                    onOpenArtwork: (id) => context.go('/artwork/$id'),
                  ),
                )
              else ...[
                // Contador compacto (y chip de retorno solo si llegó filtrado desde Estudio > Movimientos)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Mostrando ${artworks.length} de $totalMatching resultados',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Theme.of(context).colorScheme.onSurface.withOpacity(0.65),
                          ),
                        ),
                      ),
                      if (loaded.filterMovement != null)
                        InputChip(
                          label: Text(loaded.filterMovement!, style: const TextStyle(fontSize: 11.5)),
                          onDeleted: () => context.read<CatalogCubit>().resetFilters(),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                ),

                if (loaded.initiallyHiddenRestrictedCount > 0)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${loaded.artworks.length} obras registradas · '
                        '${loaded.initiallyHiddenRestrictedCount} con reproducción restringida '
                        'fuera de la vista inicial.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ),

                // GRID DE OBRAS DE ARTE (OCUPA INMEDIATAMENTE LA PANTALLA)
                Expanded(
                  child: artworks.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24.0),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text(
                                  'No hay obras disponibles en esta selección.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 16),
                                FilledButton.icon(
                                  icon: const Icon(Icons.refresh_rounded),
                                  label: const Text('Ver todas las obras'),
                                  onPressed: () => context.read<CatalogCubit>().resetFilters(),
                                ),
                              ],
                            ),
                          ),
                        )
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            int crossAxisCount = 1;
                            double aspectRatio = 0.95;
                            if (constraints.maxWidth > 1200) {
                              crossAxisCount = 4;
                              aspectRatio = 0.76;
                            } else if (constraints.maxWidth > 850) {
                              crossAxisCount = 3;
                              aspectRatio = 0.76;
                            } else if (constraints.maxWidth > 550) {
                              crossAxisCount = 2;
                              aspectRatio = 0.82;
                            }

                            return NotificationListener<ScrollNotification>(
                              onNotification: (scrollInfo) {
                                if (scrollInfo.metrics.pixels >= scrollInfo.metrics.maxScrollExtent - 200) {
                                  if (loaded.hasMoreToLoad) {
                                    context.read<CatalogCubit>().loadMoreArtworks();
                                  }
                                }
                                return false;
                              },
                              child: ListView(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                children: [
                                  GridView.builder(
                                    shrinkWrap: true,
                                    physics: const NeverScrollableScrollPhysics(),
                                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: crossAxisCount,
                                      childAspectRatio: aspectRatio,
                                      crossAxisSpacing: 16,
                                      mainAxisSpacing: 16,
                                    ),
                                    itemCount: artworks.length,
                                    itemBuilder: (context, index) {
                                      final artwork = artworks[index];
                                      final image = loaded.primaryImages[artwork.id];
                                      return ArtworkCard(
                                        artwork: artwork,
                                        image: image,
                                        onTap: () => context.go('/artwork/${artwork.id}'),
                                      );
                                    },
                                  ),
                                  if (loaded.hasMoreToLoad) ...[
                                    const SizedBox(height: 20),
                                    Center(
                                      child: OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                                        ),
                                        onPressed: () => context.read<CatalogCubit>().loadMoreArtworks(),
                                        icon: const Icon(Icons.expand_more_rounded),
                                        label: Text(
                                          'Cargar más obras maestras (${totalMatching - artworks.length} restantes)',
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
            ],
          );
        },
      ),
    );
  }
}
