import 'package:flutter/material.dart';
import 'package:art_analyst_app/data/services/open_museum_search_service.dart';
import '../../cubit/catalog_state.dart';
import 'artwork_card.dart';

/// Panel interactivo de exploración y búsqueda en vivo en museos abiertos
/// (Wikimedia Commons y Victoria & Albert Museum) con prioridad estricta de
/// Dominio Público / CC0 (Semáforo Verde) y guía de artistas disponibles.
class OpenMuseumExplorer extends StatefulWidget {
  final CatalogLoaded loaded;
  final ValueChanged<String> onSelectQuery;
  final ValueChanged<bool> onToggleOnlyPublicDomain;
  final ValueChanged<String> onSelectSourceFilter;
  final ValueChanged<String> onOpenArtwork;
  final VoidCallback onClearSearch;

  const OpenMuseumExplorer({
    super.key,
    required this.loaded,
    required this.onSelectQuery,
    required this.onToggleOnlyPublicDomain,
    required this.onSelectSourceFilter,
    required this.onOpenArtwork,
    required this.onClearSearch,
  });

  @override
  State<OpenMuseumExplorer> createState() => _OpenMuseumExplorerState();
}

class _OpenMuseumExplorerState extends State<OpenMuseumExplorer> {
  int _selectedCategoryIndex = 0;
  bool _showGuideWhenResultsExist = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final loaded = widget.loaded;
    final hasQuery = loaded.lastRemoteQuery.isNotEmpty;
    final hasResults = loaded.remoteArtworks.isNotEmpty;
    final showGuide = !hasQuery || (!loaded.isSearchingRemote && !hasResults) || _showGuideWhenResultsExist;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        // 1. Barra compacta de licencia (Dominio Público primero) + fuente de museos
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1F2620) : const Color(0xFFF1F8F2),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: const Color(0xFF2E7D32).withOpacity(isDark ? 0.45 : 0.3),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilterChip(
                    selected: loaded.onlyPublicDomainRemote,
                    onSelected: (_) => widget.onToggleOnlyPublicDomain(true),
                    selectedColor: const Color(0xFF2E7D32),
                    checkmarkColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      'Solo Dominio Público (Verde)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: loaded.onlyPublicDomainRemote
                            ? Colors.white
                            : (isDark ? Colors.white70 : const Color(0xFF1B5E20)),
                      ),
                    ),
                  ),
                  FilterChip(
                    selected: !loaded.onlyPublicDomainRemote,
                    onSelected: (_) => widget.onToggleOnlyPublicDomain(false),
                    selectedColor: const Color(0xFFEF6C00),
                    checkmarkColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      'PD primero + CC BY (Amarillo)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: !loaded.onlyPublicDomainRemote
                            ? Colors.white
                            : (isDark ? Colors.white70 : Colors.black87),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Text(
                      'Museos: ',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white70 : Colors.black54,
                      ),
                    ),
                    const SizedBox(width: 4),
                    _sourceChip('Todos', 'all', loaded.remoteSourceFilter, isDark),
                    const SizedBox(width: 6),
                    _sourceChip('Wikimedia / Museos Globales', 'wikimedia', loaded.remoteSourceFilter, isDark),
                    const SizedBox(width: 6),
                    _sourceChip('V&A Londres', 'vam', loaded.remoteSourceFilter, isDark),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 10),

        // 2. Botón plegable para abrir/ocultar la Guía de Artistas cuando ya hay resultados
        if (hasQuery && hasResults)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '«${loaded.lastRemoteQuery}»: ${loaded.remoteArtworks.length} obras '
                    '(${loaded.remotePublicDomainCount} Dominio Público'
                    '${loaded.remoteCreativeCommonsCount > 0 ? ", ${loaded.remoteCreativeCommonsCount} CC BY" : ""})',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _showGuideWhenResultsExist = !_showGuideWhenResultsExist),
                  icon: Icon(
                    _showGuideWhenResultsExist ? Icons.expand_less_rounded : Icons.explore_rounded,
                    size: 18,
                  ),
                  label: Text(
                    _showGuideWhenResultsExist ? 'Ocultar guía' : 'Artistas PD',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),

        // 3. Guía interactiva de artistas y temas disponibles en Dominio Público
        if (showGuide) ...[
          _buildDiscoveryGuide(context, isDark),
          const SizedBox(height: 16),
        ],

        // 4. Estado de carga
        if (loaded.isSearchingRemote)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Column(
              children: [
                const CircularProgressIndicator(color: Color(0xFF8B4513)),
                const SizedBox(height: 14),
                Text(
                  'Buscando «${loaded.lastRemoteQuery}» en museos abiertos…',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
                ),
                const SizedBox(height: 4),
                Text(
                  'Verificando licencias de Dominio Público y resolución de imagen',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: isDark ? Colors.white60 : Colors.black54),
                ),
              ],
            ),
          ),

        // 5. Error de red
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

        // 6. Sin resultados (por ejemplo artista moderno con derechos reservados)
        if (!loaded.isSearchingRemote &&
            loaded.remoteSearchError == null &&
            hasQuery &&
            !hasResults)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF28201B) : const Color(0xFFFFF8F1),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF8B4513).withOpacity(0.3)),
            ),
            child: Column(
              children: [
                const Icon(Icons.policy_outlined, size: 38, color: Color(0xFF8B4513)),
                const SizedBox(height: 10),
                Text(
                  'No encontramos obras libres en Dominio Público para «${loaded.lastRemoteQuery}»',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
                ),
                const SizedBox(height: 6),
                Text(
                  'Es posible que el artista siga protegido por derechos de autor (menos de 70 años desde su fallecimiento) o que el nombre esté escrito distinto en el archivo del museo. Prueba elegir un artista de la guía superior o activar «PD primero + CC BY».',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, height: 1.4, color: isDark ? Colors.white70 : Colors.black87),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    if (loaded.onlyPublicDomainRemote)
                      FilledButton.icon(
                        onPressed: () => widget.onToggleOnlyPublicDomain(false),
                        icon: const Icon(Icons.tune_rounded, size: 16),
                        label: const Text('Incluir CC BY (Amarillo)'),
                      ),
                    OutlinedButton.icon(
                      onPressed: widget.onClearSearch,
                      icon: const Icon(Icons.clear_rounded, size: 16),
                      label: const Text('Limpiar búsqueda'),
                    ),
                  ],
                ),
              ],
            ),
          ),

        // 7. Resultados en grilla responsiva (reutilizando ArtworkCard)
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

  Widget _sourceChip(String label, String value, String current, bool isDark) {
    final selected = current == value;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: selected ? FontWeight.bold : FontWeight.w500,
          color: selected ? Colors.white : (isDark ? Colors.white70 : Colors.black87),
        ),
      ),
      selected: selected,
      selectedColor: const Color(0xFF8B4513),
      visualDensity: VisualDensity.compact,
      onSelected: (_) => widget.onSelectSourceFilter(value),
    );
  }

  Widget _buildDiscoveryGuide(BuildContext context, bool isDark) {
    final categories = OpenMuseumSearchService.artistDiscoveryGuide;
    final activeCategory = categories[_selectedCategoryIndex.clamp(0, categories.length - 1)];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF231D19) : const Color(0xFFFFFBF7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFF8B4513).withOpacity(isDark ? 0.4 : 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.explore_rounded, color: Color(0xFF8B4513), size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '¿Qué artistas y obras puedes buscar en Dominio Público?',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : const Color(0xFF4E2A0E),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Regla general: artistas fallecidos hace más de 70 años (antes de ~1955) cuyas fotografías digitales son libres (CC0 / Dominio Público). Toca un artista para buscar sus obras en vivo:',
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

          // Selector horizontal de movimientos / colecciones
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

          // Chips clicables de artistas del movimiento seleccionado
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: activeCategory.artists.map((artist) {
              return ActionChip(
                avatar: const Icon(Icons.search_rounded, size: 15, color: Color(0xFF8B4513)),
                backgroundColor: isDark ? const Color(0xFF2F2620) : Colors.white,
                side: BorderSide(color: const Color(0xFF8B4513).withOpacity(0.35)),
                visualDensity: VisualDensity.compact,
                label: Text(
                  artist,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
                ),
                onPressed: () {
                  setState(() => _showGuideWhenResultsExist = false);
                  widget.onSelectQuery(artist);
                },
              );
            }).toList(),
          ),

          const SizedBox(height: 12),
          Divider(height: 1, color: Theme.of(context).dividerColor.withOpacity(0.3)),
          const SizedBox(height: 10),

          // Temas y géneros sugeridos
          Text(
            'O explora por género / técnica:',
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
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(labelEs, style: const TextStyle(fontSize: 12)),
                    onPressed: () {
                      setState(() => _showGuideWhenResultsExist = false);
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
