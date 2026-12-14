import 'package:flutter/material.dart';
import 'package:art_analyst_app/data/content/curated_artwork_introductions.dart';

/// Una invitación a observar, sin adelantar las respuestas del estudiante.
class ArtworkIntroductionCard extends StatelessWidget {
  final String artworkId;
  const ArtworkIntroductionCard({super.key, required this.artworkId});

  @override
  Widget build(BuildContext context) {
    final entry = curatedArtworkIntroductions[artworkId];
    if (entry == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.outlineVariant),
        ),
        child: ExpansionTile(
          key: PageStorageKey('artwork-introduction-$artworkId'),
          initiallyExpanded: true,
          leading: Icon(Icons.auto_stories_outlined, color: colors.primary),
          title: Text('Conoce la obra', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          subtitle: Text(entry.heading, style: theme.textTheme.bodySmall),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(entry.narrative, style: theme.textTheme.bodyMedium?.copyWith(height: 1.5)),
            const SizedBox(height: 12),
            Text('Antes de comenzar', style: theme.textTheme.labelLarge?.copyWith(color: colors.primary, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(entry.question, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.4)),
          ],
        ),
      ),
    );
  }
}
