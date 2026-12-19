import 'package:flutter/material.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:art_analyst_app/core/utils/url_helper.dart';
import 'package:art_analyst_app/data/content/curated_artwork_introductions.dart';
import '../../cubit/catalog_state.dart';

/// Selector de las tres secciones; sin depender del tamaño del viewport global.
class CatalogSectionSelector extends StatelessWidget {
  final CatalogLoaded loaded;
  final VoidCallback onCatalog;
  final VoidCallback onMuseums;
  final VoidCallback onRestricted;

  const CatalogSectionSelector({super.key, required this.loaded,
    required this.onCatalog, required this.onMuseums, required this.onRestricted});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final restrictedCount = loaded.restrictedArtworks.length;
    final catalogCount = loaded.artworks.length - restrictedCount;
    Widget option(String label, IconData icon, bool selected, Color accent,
        VoidCallback onPressed) {
      return Semantics(
        selected: selected,
        child: OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            backgroundColor: selected ? accent : colors.surfaceContainerLow,
            foregroundColor: selected ? Colors.white : colors.onSurface,
            side: BorderSide(color: selected ? accent : colors.outlineVariant),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 16),
            const SizedBox(width: 6),
            Flexible(child: Text(label, textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: LayoutBuilder(builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final wide = constraints.maxWidth >= 690 && scale <= 1.3;
        final paired = constraints.maxWidth >= 250 && scale <= 1.4;
        final width = wide ? (constraints.maxWidth - 16) / 3
            : paired ? (constraints.maxWidth - 8) / 2 : constraints.maxWidth;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(spacing: 8, runSpacing: 6, children: [
                SizedBox(width: width, child: option('Catálogo ($catalogCount)',
                  Icons.collections_bookmark_rounded,
                  !loaded.isMuseumSearchMode && !loaded.isRestrictedMode,
                  const Color(0xFF8B4513), onCatalog)),
                SizedBox(width: width, child: option('Museos Abiertos (PD)',
                  Icons.museum_rounded, loaded.isMuseumSearchMode,
                  const Color(0xFF2E7D32), onMuseums)),
                SizedBox(width: wide ? width : constraints.maxWidth,
                  child: option('Obras maestras ($restrictedCount)',
                    Icons.gavel_rounded, loaded.isRestrictedMode,
                    const Color(0xFF9F3838), onRestricted)),
            ]),
            const SizedBox(height: 6),
            Text(
              'Total registrado: ${loaded.artworks.length} ${loaded.artworks.length == 1 ? 'obra' : 'obras'}',
              style: theme.textTheme.bodySmall,
            ),
          ],
        );
      }),
    );
  }
}

/// Solo metadatos; esta vista no recibe URLs de imagen ni widgets de reproducción.
class RestrictedArtworksView extends StatelessWidget {
  final List<Artwork> artworks;
  const RestrictedArtworksView({super.key, required this.artworks});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      key: const PageStorageKey('restricted-artworks'),
      padding: const EdgeInsets.all(16),
      children: [
        Text('Obras maestras y derechos de reproducción',
          style: theme.textTheme.headlineSmall),
        const SizedBox(height: 8),
        const Text('Una pintura antigua y su reproducción digital no son lo mismo. '
          'Analiza distingue los derechos de la obra original de las condiciones '
          'de uso de cada fotografía o archivo. Esta sección reúne las fichas con '
          'semáforo rojo según la política actual del catálogo; no significa que '
          'todas las fotografías de una obra estén restringidas.'),
        const SizedBox(height: 12),
        const Text('Información educativa abierta · Consulta las condiciones de '
          'la fuente antes de descargar, modificar o redistribuir imágenes.'),
        const SizedBox(height: 20),
        if (artworks.isEmpty)
          const Text('No hay fichas con semáforo rojo en el catálogo actual.'),
        for (final artwork in artworks) _RestrictedArtworkCard(artwork: artwork),
      ],
    );
  }
}

class _RestrictedArtworkCard extends StatelessWidget {
  final Artwork artwork;
  const _RestrictedArtworkCard({required this.artwork});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entry = curatedArtworkIntroductions[artwork.id];
    final url = artwork.officialUrl;
    final uri = Uri.tryParse(url ?? '');
    final canOpen = uri != null && uri.scheme == 'https' &&
        uri.host.isNotEmpty && uri.userInfo.isEmpty;
    final institution = artwork.source == 'louvre' ? 'Museo del Louvre' : artwork.source;
    final details = [artwork.artistName, artwork.dateDisplay, artwork.department,
      artwork.medium, artwork.dimensions].whereType<String>().where((s) => s.trim().isNotEmpty).join(' · ');
    return Card(
      key: ValueKey('restricted-${artwork.id}'),
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.image_not_supported_outlined, color: theme.colorScheme.error),
            const SizedBox(width: 8),
            const Expanded(child: Text('Reproducción no disponible en Analiza (semáforo rojo)')),
          ]),
          const SizedBox(height: 12),
          Text(artwork.title, style: theme.textTheme.titleLarge),
          if (details.isNotEmpty) Text(details),
          const SizedBox(height: 6),
          Text('Fuente de catálogo: $institution'),
          const SizedBox(height: 14),
          if (entry != null) ...[
            Text(entry.heading, style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(entry.narrative),
            const SizedBox(height: 12),
          ],
          Text('Observar desde la fuente oficial', style: theme.textTheme.titleMedium),
          const SizedBox(height: 6),
          if (entry != null) Text(entry.question),
          const SizedBox(height: 6),
          const Text('1. Describe lo que ves: formas, luz, espacio y composición.\n'
            '2. Identifica los temas y busca su contexto histórico en la ficha.\n'
            '3. Explica cómo ese contexto ayuda a interpretar la obra.\n'
            '4. Registra título, autor, fecha, institución, enlace y condiciones '
            'de uso de la reproducción. Trabaja tus respuestas en tu cuaderno.'),
          const SizedBox(height: 12),
          if (canOpen)
            OutlinedButton(
              onPressed: () => openExternalUrl(context, url!, title: 'Ficha oficial: $institution'),
              child: const Text('Consultar ficha oficial', textAlign: TextAlign.center),
            )
          else
            const Text('Enlace oficial HTTPS no disponible en esta ficha.'),
        ]),
      ),
    );
  }
}
