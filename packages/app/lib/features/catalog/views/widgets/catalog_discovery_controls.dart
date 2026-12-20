import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../cubit/catalog_cubit.dart';
import '../../cubit/catalog_state.dart';

/// Búsqueda local vinculada al estado existente del catálogo, no a resultados
/// remotos ni a las fichas de consulta externa.
class CatalogDiscoveryControls extends StatefulWidget {
  final CatalogLoaded loaded;
  const CatalogDiscoveryControls({super.key, required this.loaded});

  @override
  State<CatalogDiscoveryControls> createState() => _CatalogDiscoveryControlsState();
}

class _CatalogDiscoveryControlsState extends State<CatalogDiscoveryControls> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.loaded.searchQuery);
  }

  @override
  void didUpdateWidget(covariant CatalogDiscoveryControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    final query = widget.loaded.searchQuery;
    if (_controller.text != query) {
      _controller.value = TextEditingValue(
        text: query, selection: TextSelection.collapsed(offset: query.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loaded = widget.loaded;
    final cubit = context.read<CatalogCubit>();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final filters = [loaded.filterMovement, loaded.filterArtist, loaded.filterCountry]
        .whereType<String>().toList();
    final search = TextField(
      key: const ValueKey('catalog-search'),
      controller: _controller,
      onChanged: cubit.search,
      textInputAction: TextInputAction.search,
      onSubmitted: (_) => FocusScope.of(context).unfocus(),
      decoration: InputDecoration(
        labelText: 'Buscar por título o artista',
        prefixIcon: const Icon(Icons.search),
        suffixIcon: loaded.searchQuery.isEmpty ? null : IconButton(
          tooltip: 'Borrar búsqueda',
          icon: const Icon(Icons.clear),
          onPressed: () {
            _controller.clear();
            cubit.search('');
          },
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        isDense: true,
      ),
    );
    final choices = [
      _CatalogFacetPicker(
        buttonKey: const ValueKey('catalog-filter-movement'),
        label: 'Movimiento',
        allLabel: 'Todos los movimientos',
        value: loaded.filterMovement,
        options: loaded.catalogMovementOptions,
        onChanged: cubit.filterByMovement,
      ),
      _CatalogFacetPicker(
        buttonKey: const ValueKey('catalog-filter-artist'),
        label: 'Artista',
        allLabel: 'Todos los artistas',
        value: loaded.filterArtist,
        options: loaded.catalogArtistOptions,
        onChanged: cubit.filterByArtist,
      ),
      _CatalogFacetPicker(
        buttonKey: const ValueKey('catalog-filter-country'),
        label: 'País',
        allLabel: 'Todos los países',
        description: 'Referencia cultural del artista; no indica dónde se conserva la obra.',
        value: loaded.filterCountry,
        options: loaded.catalogCountryOptions,
        onChanged: cubit.filterByCountry,
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          if (constraints.maxWidth >= 1000 && scale <= 1.25) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(flex: 2, child: search),
                for (final choice in choices) ...[
                  const SizedBox(width: 10),
                  Expanded(child: choice),
                ],
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              search,
              ExpansionTile(
                key: const PageStorageKey('catalog-discovery-filters'),
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                title: Text(filters.isEmpty ? 'Filtros' : 'Filtros (${filters.length})'),
                subtitle: filters.isEmpty ? null : Text(filters.join(' · ')),
                children: [
                  for (final choice in choices)
                    Padding(padding: const EdgeInsets.only(bottom: 8), child: choice),
                ],
              ),
            ],
          );
        }),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 4,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                'Mostrando ${loaded.catalogDisplayPage.length} de ${loaded.catalogDisplayCount} resultados',
                key: const ValueKey('catalog-results-count'),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600, color: colors.onSurfaceVariant,
                ),
              ),
            ),
            if (loaded.hasCatalogFilters)
              TextButton(
                key: const ValueKey('catalog-reset'),
                onPressed: () {
                  FocusScope.of(context).unfocus();
                  cubit.resetFilters();
                },
                child: const Text('Limpiar filtros y búsqueda'),
              ),
          ],
        ),
      ],
    );
  }
}

class _CatalogFacetPicker extends StatelessWidget {
  final Key buttonKey;
  final String label;
  final String allLabel;
  final String? description;
  final String? value;
  final List<String> options;
  final ValueChanged<String?> onChanged;

  const _CatalogFacetPicker({
    required this.buttonKey, required this.label, required this.allLabel,
    this.description, required this.value, required this.options,
    required this.onChanged,
  });

  Future<void> _pick(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final selection = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(label),
        content: SizedBox(
          width: 420,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.48),
            child: ListView(
              shrinkWrap: true,
              children: [
                if (description != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: Text(description!),
                  ),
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
    return OutlinedButton(
      key: buttonKey,
      onPressed: () => _pick(context),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: Row(children: [
        Expanded(child: Text(value == null ? label : '$label: $value')),
        const SizedBox(width: 4),
        const Icon(Icons.expand_more, size: 20),
      ]),
    );
  }
}
