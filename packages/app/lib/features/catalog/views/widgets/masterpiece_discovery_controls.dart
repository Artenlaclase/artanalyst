import 'package:flutter/material.dart';
import 'package:art_analyst_app/data/content/masterpiece_discovery.dart';
import 'masterpiece_reading_style.dart';

/// Controles exclusivos de Obras maestras. No usan el buscador del catálogo
/// normal ni ejecutan consultas de Museos Abiertos.
class MasterpieceDiscoveryControls extends StatelessWidget {
  final MasterpieceDiscovery discovery;
  final TextEditingController searchController;
  final String query;
  final String? movement;
  final String? culturalContext;
  final String? country;
  final ValueChanged<String> onSearch;
  final ValueChanged<String?> onMovement;
  final ValueChanged<String?> onContext;
  final ValueChanged<String?> onCountry;
  final VoidCallback onReset;
  final int resultCount;

  const MasterpieceDiscoveryControls({
    super.key,
    required this.discovery,
    required this.searchController,
    required this.query,
    required this.movement,
    required this.culturalContext,
    required this.country,
    required this.onSearch,
    required this.onMovement,
    required this.onContext,
    required this.onCountry,
    required this.onReset,
    required this.resultCount,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final facets = [movement, culturalContext, country].whereType<String>().toList();
    final hasFilters = facets.isNotEmpty || query.trim().isNotEmpty;
    final choices = [
      _MasterpieceFacetPicker(
        buttonKey: const ValueKey('masterpiece-filter-movement'),
        label: 'Movimiento artístico',
        allLabel: 'Todos los movimientos',
        value: movement,
        options: discovery.options(MasterpieceFacet.movement),
        onChanged: onMovement,
      ),
      _MasterpieceFacetPicker(
        buttonKey: const ValueKey('masterpiece-filter-context'),
        label: 'Contexto cultural',
        allLabel: 'Todos los contextos',
        value: culturalContext,
        options: discovery.options(MasterpieceFacet.context),
        onChanged: onContext,
      ),
      _MasterpieceFacetPicker(
        buttonKey: const ValueKey('masterpiece-filter-country'),
        label: 'País vinculado',
        allLabel: 'Todos los países',
        value: country,
        options: discovery.options(MasterpieceFacet.country),
        onChanged: onCountry,
      ),
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const MasterpieceHeading('Explorar obras maestras'),
          const SizedBox(height: 12),
          Text(
            'Buscar por título o artista',
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const ValueKey('masterpiece-search'),
            controller: searchController,
            onChanged: onSearch,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => FocusScope.of(context).unfocus(),
            decoration: InputDecoration(
              hintText: 'Ej.: Guernica, Dalí',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: query.isEmpty ? null : IconButton(
                tooltip: 'Borrar búsqueda',
                icon: const Icon(Icons.clear),
                onPressed: () {
                  searchController.clear();
                  onSearch('');
                },
              ),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: colors.outlineVariant),
              ),
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final wide = constraints.maxWidth >= 750 && scale <= 1.25;
            final fields = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final choice in choices)
                      SizedBox(
                        width: wide ? (constraints.maxWidth - 24) / 3 : constraints.maxWidth,
                        child: choice,
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Los países corresponden a vínculos culturales o biográficos, no al museo que conserva la obra.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    height: 1.4, color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            );
            return wide
                ? fields
                : ExpansionTile(
                    key: const PageStorageKey('masterpiece-filters'),
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 8),
                    title: Text(
                      facets.isEmpty ? 'Filtros de exploración'
                          : 'Filtros de exploración (${facets.length})',
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(facets.isEmpty
                        ? 'Movimiento, contexto y país'
                        : facets.join(' · ')),
                    expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [fields],
                  );
          }),
          const SizedBox(height: 8),
          const Divider(),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  'Mostrando $resultCount de ${discovery.entries.length} obras maestras',
                  key: const ValueKey('masterpiece-results-count'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    height: 1.4, fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (hasFilters)
                TextButton(
                  key: const ValueKey('masterpiece-reset'),
                  onPressed: onReset,
                  child: const Text('Limpiar filtros y búsqueda', textAlign: TextAlign.center),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Selector explícito, con texto que puede ocupar varias líneas y lista
/// desplazable. El diálogo mantiene todos los valores de la colección.
class _MasterpieceFacetPicker extends StatelessWidget {
  final Key buttonKey;
  final String label;
  final String allLabel;
  final String? value;
  final List<String> options;
  final ValueChanged<String?> onChanged;

  const _MasterpieceFacetPicker({
    required this.buttonKey,
    required this.label,
    required this.allLabel,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  Future<void> _pick(BuildContext context) async {
    final selection = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(label),
        content: SizedBox(
          width: 420,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.5,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  title: Text(allLabel),
                  selected: value == null,
                  trailing: value == null ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.of(dialogContext).pop(''),
                ),
                for (final option in options)
                  ListTile(
                    title: Text(option),
                    selected: value == option,
                    trailing: value == option ? const Icon(Icons.check) : null,
                    onTap: () => Navigator.of(dialogContext).pop(option),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancelar'),
          ),
        ],
      ),
    );
    if (!context.mounted || selection == null) return;
    onChanged(selection.isEmpty ? null : selection);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: theme.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
        )),
        const SizedBox(height: 5),
        OutlinedButton(
          key: buttonKey,
          onPressed: () => _pick(context),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            minimumSize: const Size(0, 48),
          ),
          child: Row(
            children: [
              Expanded(child: Text(value ?? allLabel)),
              const SizedBox(width: 6),
              const Icon(Icons.expand_more, size: 20),
            ],
          ),
        ),
      ],
    );
  }
}
