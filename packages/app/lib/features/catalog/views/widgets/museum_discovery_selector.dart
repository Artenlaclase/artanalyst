import 'package:flutter/material.dart';
import 'package:art_analyst_app/data/services/open_museum_search_service.dart';

/// Selector de consultas; mantiene una seleccion pendiente independiente de los resultados.
class MuseumDiscoverySelector extends StatefulWidget {
  final String currentQuery;
  final bool busy;
  final ValueChanged<String> onSelectQuery;

  const MuseumDiscoverySelector({super.key, required this.currentQuery,
    required this.busy, required this.onSelectQuery});

  @override
  State<MuseumDiscoverySelector> createState() => _MuseumDiscoverySelectorState();
}

class _MuseumDiscoverySelectorState extends State<MuseumDiscoverySelector> {
  int _selectedCategoryIndex = 0;
  bool _byArtist = true;
  String? _selectedArtist;
  String? _selectedTheme;

  @override
  void initState() {
    super.initState();
    _syncSelection(widget.currentQuery);
  }

  @override
  void didUpdateWidget(covariant MuseumDiscoverySelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentQuery != widget.currentQuery) {
      _syncSelection(widget.currentQuery);
    }
  }

  void _syncSelection(String query) {
    final categories = OpenMuseumSearchService.artistDiscoveryGuide;
    for (var i = 0; i < categories.length; i++) {
      for (final artist in categories[i].artists) {
        if (artist.toLowerCase() == query.toLowerCase()) {
          _byArtist = true;
          _selectedCategoryIndex = i;
          _selectedArtist = artist;
          return;
        }
      }
    }
    if (OpenMuseumSearchService.suggestedThemes.contains(query)) {
      _byArtist = false;
      _selectedTheme = query;
    } else if (query.isEmpty) {
      _byArtist = true;
      _selectedCategoryIndex = 0;
      _selectedArtist = null;
      _selectedTheme = null;
    }
  }

  String _displayQueryLabel(String query) =>
      OpenMuseumSearchService.themeLabelsEs[query] ?? query;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final categories = OpenMuseumSearchService.artistDiscoveryGuide;
    final activeCategory = categories[_selectedCategoryIndex];
    final busy = widget.busy;
    final draftQuery = _byArtist ? _selectedArtist : _selectedTheme;
    final currentQuery = widget.currentQuery;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF231D19) : const Color(0xFFFFFBF7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Explorar Museos Abiertos',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text('Selecciona cómo explorar. La búsqueda solo comienza al pulsar el botón.'),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                key: const ValueKey('museum-mode-artist'),
                label: const Text('Por artista'),
                selected: _byArtist,
                onSelected: busy ? null : (_) => setState(() => _byArtist = true),
              ),
              ChoiceChip(
                key: const ValueKey('museum-mode-theme'),
                label: const Text('Por género o técnica'),
                selected: !_byArtist,
                onSelected: busy ? null : (_) => setState(() => _byArtist = false),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_byArtist) ...[
            const Text('1. Categoría artística', style: TextStyle(fontWeight: FontWeight.w600)),
            DropdownButton<int>(
              key: const ValueKey('museum-category'),
              isExpanded: true,
              value: _selectedCategoryIndex,
              items: List.generate(categories.length, (index) => DropdownMenuItem<int>(
                value: index,
                child: Text(categories[index].movement, overflow: TextOverflow.ellipsis),
              )),
              onChanged: busy ? null : (index) {
                if (index == null || index == _selectedCategoryIndex) return;
                setState(() {
                  _selectedCategoryIndex = index;
                  _selectedArtist = null;
                });
              },
            ),
            const SizedBox(height: 8),
            const Text('2. Artista', style: TextStyle(fontWeight: FontWeight.w600)),
            DropdownButton<String>(
              key: const ValueKey('museum-artist'),
              isExpanded: true,
              value: _selectedArtist,
              hint: const Text('Selecciona un artista'),
              items: activeCategory.artists.map((artist) => DropdownMenuItem<String>(
                value: artist,
                child: Text(artist, overflow: TextOverflow.ellipsis),
              )).toList(),
              onChanged: busy ? null : (artist) => setState(() => _selectedArtist = artist),
            ),
          ] else ...[
            const Text('Género o técnica', style: TextStyle(fontWeight: FontWeight.w600)),
            DropdownButton<String>(
              key: const ValueKey('museum-theme'),
              isExpanded: true,
              value: _selectedTheme,
              hint: const Text('Selecciona un género o técnica'),
              items: OpenMuseumSearchService.suggestedThemes.map((theme) => DropdownMenuItem<String>(
                value: theme,
                child: Text(_displayQueryLabel(theme), overflow: TextOverflow.ellipsis),
              )).toList(),
              onChanged: busy ? null : (theme) => setState(() => _selectedTheme = theme),
            ),
          ],
          const SizedBox(height: 12),
          if (draftQuery != null && draftQuery != currentQuery)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('Selección pendiente: ${_displayQueryLabel(draftQuery)}'),
            ),
          FilledButton.icon(
            key: const ValueKey('museum-explore'),
            onPressed: busy || draftQuery == null ? null : () => widget.onSelectQuery(draftQuery),
            icon: const Icon(Icons.search),
            label: const Text('Explorar colección'),
          ),
          const SizedBox(height: 8),
          const Text('Disponibilidad de reproducciones según los metadatos de la fuente.',
              style: TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}
