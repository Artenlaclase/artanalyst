import 'package:flutter/material.dart';
import 'package:art_analyst_app/data/services/open_museum_search_service.dart';
import '../../cubit/catalog_state.dart';
import 'artwork_card.dart';
import 'museum_discovery_selector.dart';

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
  String _displayQueryLabel(String query) {
    return OpenMuseumSearchService.themeLabelsEs[query] ?? query;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final loaded = widget.loaded;
    final hasQuery = loaded.lastRemoteQuery.isNotEmpty;
    final hasResults = loaded.remoteArtworks.isNotEmpty;
    final showResults = hasResults && !loaded.isSearchingRemote && loaded.remoteSearchError == null;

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
        MuseumDiscoverySelector(
          currentQuery: loaded.lastRemoteQuery,
          busy: loaded.isSearchingRemote,
          onSelectQuery: widget.onSelectQuery,
        ),
        const SizedBox(height: 16),
        if (hasQuery && showResults)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Resultados actuales: ${_displayQueryLabel(loaded.lastRemoteQuery)} • '
              '${loaded.remoteArtworks.length} reproducciones',
              key: const ValueKey('museum-results-label'),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
            ),
          ),

        // 3. Estado de carga
        if (loaded.isSearchingRemote)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Column(
              children: [
                const CircularProgressIndicator(color: Color(0xFF2E7D32)),
                const SizedBox(height: 14),
                Text(
                  'Buscando reproducciones de ${_displayQueryLabel(loaded.lastRemoteQuery)}…',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
                ),
                const SizedBox(height: 4),
                Text(
                  'Consultando Wikimedia Commons',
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
                  'Elige otra colección y pulsa Explorar colección.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: isDark ? Colors.white70 : Colors.black54),
                ),
              ],
            ),
          ),

        // 6. Grilla responsiva de obras en Dominio Público
        if (showResults)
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

              final tileWidth = (constraints.maxWidth -
                      16 * (crossAxisCount - 1)) / crossAxisCount;
              final textScale = MediaQuery.textScalerOf(context).scale(1);
              final minimumHeight = 460.0 +
                  (textScale > 1 ? (textScale - 1) * 300 : 0);
              final tileHeight = tileWidth / aspectRatio;

              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  mainAxisExtent: tileHeight < minimumHeight ? minimumHeight : tileHeight,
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

}
