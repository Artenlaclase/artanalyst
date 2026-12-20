import 'package:flutter/material.dart';
import 'package:art_analyst_app/core/utils/url_helper.dart';
import 'package:art_analyst_app/data/content/educational_masterpieces.dart';
import 'masterpiece_reading_style.dart';

/// La ficha no puede recibir un ArtworkImage ni enviar al visor de análisis.
/// Las únicas acciones externas abren páginas documentales, nunca imágenes.
class EducationalMasterpieceCard extends StatelessWidget {
  final EducationalMasterpiece entry;

  const EducationalMasterpieceCard({super.key, required this.entry});

  Widget _link(BuildContext context, String label, String url, {bool primary = false}) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return const MasterpieceBody('Enlace HTTPS no disponible.');
    }
    return MasterpieceLinkButton(
      label: label,
      onPressed: () => openExternalUrl(context, url, title: label),
      primary: primary,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const gap = SizedBox(height: 16);
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: PageStorageKey('expanded-${entry.id}'),
        tilePadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        childrenPadding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        title: MasterpieceTitle(entry.title),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Text(
              '${entry.artist} · ${entry.date}',
              style: theme.textTheme.bodyLarge?.copyWith(
                fontSize: 16, height: 1.4, fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Consulta externa · sin reproducción en Analiza',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 13, height: 1.4, color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
        children: [
          MasterpieceMetadata(items: [
            if (entry.sourceTitle.isNotEmpty)
              MasterpieceMetadataItem('Título en la fuente', entry.sourceTitle),
            MasterpieceMetadataItem('Datos de la obra',
              '${entry.movement}\n${entry.medium} · ${entry.dimensions}'),
            MasterpieceMetadataItem('Institución', [
              entry.institution,
              if (entry.inventory.isNotEmpty) 'Inventario: ${entry.inventory}',
            ].join('\n')),
            if (entry.relatedCountries.isNotEmpty)
              MasterpieceMetadataItem('Países vinculados', entry.relatedCountries.join(' · ')),
            if (entry.culturalContexts.isNotEmpty)
              MasterpieceMetadataItem('Contexto cultural', entry.culturalContexts.join(' · ')),
          ]),
          gap,
          MasterpiecePanel(
            title: 'Conoce la obra',
            body: entry.narrative,
            kind: MasterpiecePanelKind.context,
          ),
          const SizedBox(height: 12),
          _link(context, entry.consultationLabel, entry.consultationUrl, primary: true),
          const SizedBox(height: 26),
          const MasterpieceHeading('Guía de observación · Panofsky'),
          const SizedBox(height: 6),
          const MasterpieceBody('Observa la obra en la fuente externa y responde en tu cuaderno.'),
          gap,
          MasterpiecePanel(
            title: '1. Preiconográfico · ¿Qué ves?',
            body: entry.preiconography,
            kind: MasterpiecePanelKind.question,
          ),
          const SizedBox(height: 10),
          MasterpiecePanel(
            title: '2. Iconográfico · ¿Qué reconoces?',
            body: entry.iconography,
            kind: MasterpiecePanelKind.question,
          ),
          const SizedBox(height: 10),
          MasterpiecePanel(
            title: '3. Iconológico · ¿Cómo lo interpretas?',
            body: entry.iconology,
            kind: MasterpiecePanelKind.question,
          ),
          gap,
          MasterpiecePanel(
            title: 'Pista de observación (no respuesta única)',
            body: entry.observationHint,
            kind: MasterpiecePanelKind.hint,
          ),
          gap,
          MasterpiecePanel(
            title: '4. Contrasta tu interpretación',
            body: entry.corrective,
            kind: MasterpiecePanelKind.correction,
          ),
          const SizedBox(height: 24),
          MasterpiecePanel(
            title: 'Derechos de reproducción',
            body: entry.rightsNote,
            kind: MasterpiecePanelKind.rights,
            action: entry.rightsUrl != entry.consultationUrl
                ? _link(context, 'Consultar referencia de derechos', entry.rightsUrl)
                : const MasterpieceBody('Los créditos de derechos están en la ficha de consulta.'),
          ),
        ],
      ),
    );
  }
}
