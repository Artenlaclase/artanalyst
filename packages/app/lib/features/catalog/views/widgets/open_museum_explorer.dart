import 'package:flutter/material.dart';
import 'package:art_analyst_app/data/services/open_museum_search_service.dart';
import '../../cubit/catalog_state.dart';
import 'artwork_card.dart';

/// Explorador de reproducciones con licencia acreditada en Wikimedia Commons.
class OpenMuseumExplorer extends StatefulWidget {
  final CatalogLoaded loaded;
  final ValueChanged<String> onSelectQuery;
  final ValueChanged<String> onOpenArtwork;

  const OpenMuseumExplorer({
    super.key,
    required this.loaded,
    required this.onSelectQuery,
    required this.onOpenArtwork,
  });

  @override
  State<OpenMuseumExplorer> createState() => _OpenMuseumExplorerState();
}

class _OpenMuseumExplorerState extends State<OpenMuseumExplorer> {
  int _selectedCategoryIndex = 0;
  bool _showOptionsWhenResultsExist = false;

  String _displayQueryLabel(String query) {
    return OpenMuseumSearchService.themeLabelsEs[query] ?? query;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final loaded = widget.loaded;
    final hasQuery = loaded.lastRemoteQuery.isNotEmpty;
    final hasResults = loaded.remoteArtworks.isNotEmpty;
    final showOptions = !hasQuery || (!loaded.isSearchingRemote && !hasResults) || _showOptionsWhenResultsExist;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text(
            'Fuente activa: Wikimedia Commons (CC0/PDM según metadatos). '
            'Consulta directa al V&A suspendida mientras se verifican sus permisos.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12),
          ),
        ),
        // 1. Resumen compacto cuando ya hay una selección activa con obras
        if (hasQuery && hasResults)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                const Icon(Icons.verified_rounded, size: 18, color: Color(0xFF2E7D32)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${_displayQueryLabel(loaded.lastRemoteQuery)} • ${loaded.remoteArtworks.length} obras en Dominio Público',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _showOptionsWhenResultsExist = !_showOptionsWhenResultsExist),
                  icon: Icon(
                    _showOptionsWhenResultsExist ? Icons.expand_less_rounded : Icons.apps_rounded,
                    size: 18,
                  ),
                  label: Text(
                    _showOptionsWhenResultsExist ? 'Ocultar' : 'Cambiar',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),

        // 2. Panel de opciones visibles (artistas y temas en Dominio Público)
        if (showOptions) ...[
          _buildDiscoveryOptions(context, isDark),
          const SizedBox(height: 16),
        ],

        // 3. Estado de carga
        if (loaded.isSearchingRemote)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Column(
              children: [
                const CircularProgressIndicator(color: Color(0xFF2E7D32)),
                const SizedBox(height: 14),
                Text(
                  'Cargando obras en Dominio Público de ${_displayQueryLabel(loaded.lastRemoteQuery)}…',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
                ),
                const SizedBox(height: 4),
                Text(
                  'Conectando con colecciones abiertas de museos',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: isDark ? Colors.white60 : Colors.black54),
                ),
              ],
            ),
          ),

        // 4. Error de red
        if (!loaded.isSearchingRemote && loaded.remoteSearchError != null)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.red.withOpacity(0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.red.withOpacity(0.35)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.cloud_off_rounded, color: Colors.red),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        loaded.remoteSearchError!,
                        style: const TextStyle(fontSize: 13),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => widget.onSelectQuery(loaded.lastRemoteQuery),
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: const Text('Reintentar'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

        // 5. Sin resultados momentáneos
        if (!loaded.isSearchingRemote &&
            loaded.remoteSearchError == null &&
            hasQuery &&
            !hasResults)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF28201B) : const Color(0xFFFFF8F1),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF8B4513).withOpacity(0.3)),
            ),
            child: Column(
              children: [
                const Icon(Icons.museum_outlined, size: 34, color: Color(0xFF8B4513)),
                const SizedBox(height: 8),
                Text(
                  'No se encontraron imágenes con licencia acreditada para «${_displayQueryLabel(loaded.lastRemoteQuery)}» en este momento.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                ),
                const SizedBox(height: 6),
                Text(
                  'Elige otro artista o género de las opciones superiores.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: isDark ? Colors.white70 : Colors.black54),
                ),
              ],
            ),
          ),

        // 6. Grilla responsiva de obras en Dominio Público
        if (!loaded.isSearchingRemote && hasResults)
          LayoutBuilder(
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

              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  childAspectRatio: aspectRatio,
                  crossAxisSpacing: 16,
                  mainAxisSpacing: 16,
                ),
                itemCount: loaded.remoteArtworks.length,
                itemBuilder: (context, index) {
                  final artwork = loaded.remoteArtworks[index];
                  final image = loaded.remoteImages[artwork.id];
                  return ArtworkCard(
                    artwork: artwork,
                    image: image,
                    onTap: () => widget.onOpenArtwork(artwork.id),
                  );
                },
              );
            },
          ),
      ],
    );
  }

  Widget _buildDiscoveryOptions(BuildContext context, bool isDark) {
    final categories = OpenMuseumSearchService.artistDiscoveryGuide;
    final activeCategory = categories[_selectedCategoryIndex.clamp(0, categories.length - 1)];
    final selectedQuery = widget.loaded.lastRemoteQuery;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF231D19) : const Color(0xFFFFFBF7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFF2E7D32).withOpacity(isDark ? 0.45 : 0.28),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.verified_rounded, color: Color(0xFF2E7D32), size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Elige un artista o género en Dominio Público',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : const Color(0xFF1B5E20),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Explora reproducciones declaradas de dominio público o CC0 por la fuente. La disponibilidad depende de sus metadatos.',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: isDark ? Colors.white70 : Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Categorías / movimientos visibles
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: List.generate(categories.length, (idx) {
                final cat = categories[idx];
                final isSelected = idx == _selectedCategoryIndex;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    selected: isSelected,
                    selectedColor: const Color(0xFF8B4513),
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      cat.movement,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                        color: isSelected ? Colors.white : (isDark ? Colors.white70 : Colors.black87),
                      ),
                    ),
                    onSelected: (_) => setState(() => _selectedCategoryIndex = idx),
                  ),
                );
              }),
            ),
          ),

          const SizedBox(height: 10),

          // Botones visibles de artistas del movimiento seleccionado
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: activeCategory.artists.map((artist) {
              final isActive = selectedQuery.toLowerCase() == artist.toLowerCase();
              return ChoiceChip(
                selected: isActive,
                selectedColor: const Color(0xFF2E7D32),
                backgroundColor: isDark ? const Color(0xFF2F2620) : Colors.white,
                side: BorderSide(
                  color: isActive
                      ? const Color(0xFF2E7D32)
                      : const Color(0xFF8B4513).withOpacity(0.35),
                ),
                visualDensity: VisualDensity.compact,
                label: Text(
                  artist,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: isActive
                        ? Colors.white
                        : (isDark ? Colors.white : Colors.black87),
                  ),
                ),
                onSelected: (_) {
                  setState(() => _showOptionsWhenResultsExist = false);
                  widget.onSelectQuery(artist);
                },
              );
            }).toList(),
          ),

          const SizedBox(height: 12),
          Divider(height: 1, color: Theme.of(context).dividerColor.withOpacity(0.3)),
          const SizedBox(height: 10),

          // Temas y géneros visibles
          Text(
            'Explorar por género o técnica:',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.bold,
              color: isDark ? Colors.white70 : Colors.black54,
            ),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: OpenMuseumSearchService.suggestedThemes.map((themeKey) {
                final labelEs = OpenMuseumSearchService.themeLabelsEs[themeKey] ?? themeKey;
                final isActive = selectedQuery.toLowerCase() == themeKey.toLowerCase();
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    selected: isActive,
                    selectedColor: const Color(0xFF2E7D32),
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      labelEs,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
                        color: isActive ? Colors.white : (isDark ? Colors.white70 : Colors.black87),
                      ),
                    ),
                    onSelected: (_) {
                      setState(() => _showOptionsWhenResultsExist = false);
                      widget.onSelectQuery(themeKey);
                    },
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}
