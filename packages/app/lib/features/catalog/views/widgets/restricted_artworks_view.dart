import 'package:flutter/material.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:art_analyst_app/core/utils/url_helper.dart';
import 'package:art_analyst_app/data/content/curated_artwork_introductions.dart';
import '../../cubit/catalog_state.dart';
import 'package:art_analyst_app/data/content/educational_masterpieces.dart';
import 'educational_masterpiece_card.dart';
import 'masterpiece_reading_style.dart';
import 'package:art_analyst_app/data/content/masterpiece_discovery.dart';
import 'masterpiece_discovery_controls.dart';

/// Selector de las tres secciones; sin depender del tamaño del viewport global.
class CatalogSectionSelector extends StatelessWidget {
  final CatalogLoaded loaded;
  final VoidCallback onCatalog;
  final VoidCallback onMuseums;
  final VoidCallback onRestricted;
  final bool museumsLocked;
  final bool masterpiecesLocked;

  const CatalogSectionSelector({super.key, required this.loaded,
    required this.onCatalog, required this.onMuseums, required this.onRestricted,
    this.museumsLocked = false, this.masterpiecesLocked = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final masterpieceCount = loaded.masterpieceCount;
    final catalogCount = loaded.ordinaryRegisteredCount;
    final total = loaded.totalRegisteredCount;
    Widget option(String label, IconData icon, bool selected, Color accent,
        VoidCallback onPressed) {
      final tint = theme.brightness == Brightness.dark ? colors.onSurface : accent;
      return Semantics(
        selected: selected,
        child: OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 50),
            backgroundColor: selected ? accent : colors.surface,
            foregroundColor: selected ? Colors.white : colors.onSurface,
            side: BorderSide(
              color: selected ? accent : colors.outlineVariant,
              width: selected ? 2 : 1,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 20, color: selected ? Colors.white : tint),
            const SizedBox(width: 8),
            Flexible(child: Text(label, textAlign: TextAlign.center,
              style: TextStyle(fontWeight: selected ? FontWeight.w800 : FontWeight.w600))),
          ]),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: LayoutBuilder(builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final wide = constraints.maxWidth >= 690 && scale <= 1.3;
        final paired = constraints.maxWidth >= 300 && scale <= 1.3;
        final catalog = option('Catálogo ($catalogCount)',
          Icons.collections_bookmark_rounded,
          !loaded.isMuseumSearchMode && !loaded.isRestrictedMode,
          const Color(0xFF8B4513), onCatalog);
        final museums = option('Museos Abiertos (PD)',
          museumsLocked ? Icons.lock_outline_rounded : Icons.museum_rounded,
          loaded.isMuseumSearchMode,
          const Color(0xFF2E7D32), onMuseums);
        final masterpieces = option('Obras maestras ($masterpieceCount)',
          masterpiecesLocked ? Icons.lock_outline_rounded : Icons.gavel_rounded,
          loaded.isRestrictedMode,
          const Color(0xFF9F3838), onRestricted);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (wide || paired)
              IntrinsicHeight(child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: catalog),
                  const SizedBox(width: 8),
                  Expanded(child: museums),
                  if (wide) ...[
                    const SizedBox(width: 8),
                    Expanded(child: masterpieces),
                  ],
                ],
              ))
            else ...[
              catalog,
              const SizedBox(height: 8),
              museums,
            ],
            if (!wide) ...[
              const SizedBox(height: 8),
              masterpieces,
            ],
            const SizedBox(height: 6),
            Text(
              'Total registrado: ${total} ${total == 1 ? 'obra' : 'obras'}',
              style: theme.textTheme.bodySmall,
            ),
          ],
        );
      }),
    );
  }
}

/// Solo metadatos; esta vista no recibe URLs de imagen ni widgets de reproducción.
class RestrictedArtworksView extends StatefulWidget {
  final List<Artwork> artworks;
  final List<EducationalMasterpiece> educationalArtworks;

  /// Las colecciones pequeñas se exploran directamente. Umbral configurable
  /// para futuras ampliaciones sin reescribir ni eliminar el buscador.
  final int discoveryThreshold;
  static const defaultDiscoveryThreshold = 30;

  const RestrictedArtworksView({
    super.key,
    required this.artworks,
    this.educationalArtworks = const [],
    this.discoveryThreshold = defaultDiscoveryThreshold,
  }) : assert(discoveryThreshold >= 0);

  @override
  State<RestrictedArtworksView> createState() => _RestrictedArtworksViewState();
}

class _RestrictedArtworksViewState extends State<RestrictedArtworksView> {
  final _searchController = TextEditingController();
  late MasterpieceDiscovery _discovery;
  String _query = '';
  String? _movement;
  String? _culturalContext;
  String? _country;

  bool get _showDiscovery => _discovery.entries.length > widget.discoveryThreshold;

  void _loadDiscovery() {
    _discovery = MasterpieceDiscovery(
      restricted: widget.artworks,
      educational: widget.educationalArtworks,
    );
  }

  @override
  void initState() {
    super.initState();
    _loadDiscovery();
  }

  @override
  void didUpdateWidget(covariant RestrictedArtworksView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _loadDiscovery();
    // Una incorporación o retiro del catálogo no deja filtros inválidos.
    if (!_showDiscovery) {
      _clearValues();
    } else {
      if (!_discovery.options(MasterpieceFacet.movement).contains(_movement)) _movement = null;
      if (!_discovery.options(MasterpieceFacet.context).contains(_culturalContext)) _culturalContext = null;
      if (!_discovery.options(MasterpieceFacet.country).contains(_country)) _country = null;
    }
  }

  void _clearValues() {
    _searchController.clear();
    _query = '';
    _movement = null;
    _culturalContext = null;
    _country = null;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final matches = !_showDiscovery ? _discovery.entries : _discovery.matching(
      query: _query,
      movement: _movement,
      context: _culturalContext,
      country: _country,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final edge = constraints.maxWidth > 984
            ? (constraints.maxWidth - 960) / 2
            : 12.0;
        return ListView(
          key: const PageStorageKey('restricted-artworks'),
          padding: EdgeInsets.fromLTRB(edge, 14, edge, 24),
          children: [
            Text(
              'Obras maestras y derechos de reproducción',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                height: 1.25,
                color: colors.onSurface,
              ),
            ),
            const SizedBox(height: 12),
            // La información de derechos continúa disponible sin ocupar
            // toda la primera pantalla.
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const ExpansionTile(
                key: PageStorageKey('masterpiece-rights-intro'),
                tilePadding: EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                childrenPadding: EdgeInsets.fromLTRB(14, 0, 14, 14),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                title: Text('Sobre los derechos de reproducción',
                  style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('Consulta educativa sin reproducción incorporada'),
                children: [
                  MasterpieceBody('Una pintura antigua y su reproducción digital no son lo mismo. '
                    'Analiza distingue los derechos de la obra original de las condiciones '
                    'de uso de cada fotografía o archivo. Aquí encontrarás fichas con '
                    'semáforo rojo y obras de consulta externa sin reproducción incorporada. '
                    'Esto no significa que todas las fotografías de esas obras estén restringidas.'),
                  SizedBox(height: 12),
                  MasterpieceBody('Información educativa · Consulta las condiciones de '
                    'la fuente antes de descargar, modificar o redistribuir imágenes.'),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (_showDiscovery) ...[
              MasterpieceDiscoveryControls(
                discovery: _discovery,
                searchController: _searchController,
                query: _query,
                movement: _movement,
                culturalContext: _culturalContext,
                country: _country,
                onSearch: (value) => setState(() => _query = value),
                onMovement: (value) => setState(() => _movement = value),
                onContext: (value) => setState(() => _culturalContext = value),
                onCountry: (value) => setState(() => _country = value),
                onReset: () => setState(_clearValues),
                resultCount: matches.length,
              ),
              const SizedBox(height: 20),
            ],
            if (_discovery.entries.isEmpty)
              const Text('No hay fichas con semáforo rojo en el catálogo actual.')
            else if (matches.isEmpty)
              const MasterpieceBody('No se encontraron obras maestras con estos criterios. '
                'Prueba otra búsqueda o limpia los filtros.')
            else
              for (final discovery in matches)
                if (discovery.restrictedArtwork != null)
                  _RestrictedArtworkCard(
                    key: ValueKey('restricted-row-${discovery.id}'),
                    artwork: discovery.restrictedArtwork!,
                    discovery: discovery,
                  )
                else
                  EducationalMasterpieceCard(
                    key: PageStorageKey(discovery.id),
                    entry: discovery.educationalArtwork!,
                  ),
          ],
        );
      },
    );
  }
}

class _RestrictedArtworkCard extends StatelessWidget {
  final Artwork artwork;
  final MasterpieceDiscoveryEntry discovery;
  const _RestrictedArtworkCard({super.key, required this.artwork, required this.discovery});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final entry = curatedArtworkIntroductions[artwork.id];
    final url = artwork.officialUrl;
    final uri = Uri.tryParse(url ?? '');
    final canOpen = uri != null && uri.scheme == 'https' &&
        uri.host.isNotEmpty && uri.userInfo.isEmpty;
    final institution = artwork.source == 'louvre' ? 'Museo del Louvre' : artwork.source;
    final byline = [artwork.artistName, artwork.dateDisplay]
        .whereType<String>().where((s) => s.trim().isNotEmpty).join(' · ');
    final details = [artwork.department, artwork.medium, artwork.dimensions]
        .whereType<String>().where((s) => s.trim().isNotEmpty).join(' · ');
    const gap = SizedBox(height: 16);
    return Card(
      key: ValueKey('restricted-${artwork.id}'),
      margin: const EdgeInsets.only(bottom: 14),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: PageStorageKey('expanded-restricted-${artwork.id}'),
        initiallyExpanded: true,
        tilePadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        childrenPadding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        title: MasterpieceTitle(artwork.title),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (byline.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(byline, style: theme.textTheme.bodyLarge?.copyWith(
                fontSize: 16, height: 1.4, fontWeight: FontWeight.w500,
              )),
            ],
            const SizedBox(height: 8),
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.errorContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.image_not_supported_outlined, size: 18, color: colors.onErrorContainer),
                  const SizedBox(width: 8),
                  Expanded(child: Text(
                    'Reproducción no disponible en Analiza (semáforo rojo)',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                      color: colors.onErrorContainer,
                    ),
                  )),
                ]),
              ),
            ),
          ],
        ),
        children: [
          MasterpieceMetadata(items: [
            if (details.isNotEmpty) MasterpieceMetadataItem('Datos de la obra', details),
            MasterpieceMetadataItem('Institución', 'Fuente de catálogo: $institution'),
            MasterpieceMetadataItem('Países vinculados', discovery.countries.join(' · ')),
            MasterpieceMetadataItem('Contexto cultural', discovery.contexts.join(' · ')),
          ]),
          if (entry != null) ...[
            gap,
            MasterpiecePanel(
              title: entry.heading,
              body: entry.narrative,
              kind: MasterpiecePanelKind.context,
            ),
          ],
          const SizedBox(height: 12),
          if (canOpen)
            MasterpieceLinkButton(
              label: 'Consultar ficha oficial',
              primary: true,
              onPressed: () => openExternalUrl(context, url!, title: 'Ficha oficial: $institution'),
            )
          else
            const MasterpieceBody('Enlace oficial HTTPS no disponible en esta ficha.'),
          const SizedBox(height: 26),
          const MasterpieceHeading('Observar desde la fuente oficial'),
          if (entry != null) ...[
            const SizedBox(height: 8),
            MasterpiecePanel(
              title: 'Pregunta de observación',
              body: entry.question,
              kind: MasterpiecePanelKind.question,
            ),
          ],
          gap,
          const MasterpiecePanel(
            title: '1. Preiconográfico · ¿Qué ves?',
            body: 'Describe lo que ves: formas, luz, espacio y composición.',
            kind: MasterpiecePanelKind.question,
          ),
          const SizedBox(height: 10),
          const MasterpiecePanel(
            title: '2. Iconográfico · ¿Qué reconoces?',
            body: 'Identifica los temas y busca su contexto histórico en la ficha.',
            kind: MasterpiecePanelKind.question,
          ),
          const SizedBox(height: 10),
          const MasterpiecePanel(
            title: '3. Iconológico · ¿Cómo lo interpretas?',
            body: 'Explica cómo ese contexto ayuda a interpretar la obra.',
            kind: MasterpiecePanelKind.question,
          ),
          gap,
          const MasterpiecePanel(
            title: '4. Contrasta tu interpretación',
            body: 'Registra título, autor, fecha, institución, enlace y condiciones '
              'de uso de la reproducción. Trabaja tus respuestas en tu cuaderno.',
            kind: MasterpiecePanelKind.correction,
          ),
        ],
      ),
    );
  }
}
