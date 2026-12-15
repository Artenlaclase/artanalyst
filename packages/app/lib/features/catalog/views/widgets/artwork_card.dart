import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:art_analyst_app/features/licensing/widgets/license_badge.dart';
import 'package:art_analyst_app/core/widgets/smart_artwork_image.dart';

/// Catalog card presenting an artwork with its metadata and license semaphore.
class ArtworkCard extends StatelessWidget {
  final Artwork artwork;
  final ArtworkImage? image;
  final VoidCallback onTap;

  const ArtworkCard({
    super.key,
    required this.artwork,
    this.image,
    required this.onTap,
  });

  /// Shared sizing policy for the curated catalog and open museum grids.
  /// The image keeps its 60% share; reserve enough height for the remaining
  /// 40%, including wrapped metadata, text scaling and the analysis action.
  static SliverGridDelegateWithFixedCrossAxisCount gridDelegate(
    BuildContext context, {
    required double availableWidth,
    required Iterable<Artwork> artworks,
  }) {
    final columns = availableWidth > 1200
        ? 4
        : availableWidth > 850
            ? 3
            : availableWidth > 550
                ? 2
                : 1;
    final aspectRatio = columns == 1 ? 0.95 : columns == 2 ? 0.82 : 0.76;
    const spacing = 16.0;
    final tileWidth = (availableWidth - spacing * (columns - 1)) / columns;
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final margin = (CardTheme.of(context).margin ?? const EdgeInsets.all(4))
        .resolve(direction);
    final bodyWidth = math.max(1.0, tileWidth - margin.horizontal - 28);
    final defaultStyle = Theme.of(context).textTheme.bodyMedium ??
        const TextStyle(fontSize: 14);

    double textHeight(String text, TextStyle style, double width, {int? maxLines}) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: defaultStyle.merge(style)),
        textDirection: direction,
        textScaler: scaler,
        locale: Localizations.maybeLocaleOf(context),
        maxLines: maxLines,
        ellipsis: maxLines == null ? null : '…',
      )..layout(maxWidth: math.max(1.0, width));
      final height = painter.height;
      painter.dispose();
      return height;
    }

    final actionHeight = math.max(18.0, textHeight(
      'Analizar con Panofsky',
      const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
      bodyWidth - 26,
    ));
    var maxDetails = 0.0;
    for (final artwork in artworks) {
      var details = 20.0 + 12.0 + actionHeight; // padding and safety gap
      if (artwork.department != null && artwork.department!.isNotEmpty) {
        details += 11 + textHeight(artwork.department!,
          const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
          bodyWidth - 16,
        );
      }
      details += textHeight(artwork.title,
        const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, height: 1.25),
        bodyWidth, maxLines: 2,
      );
      details += 5 + textHeight(artwork.artistName ?? 'Artista desconocido',
        const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        bodyWidth, maxLines: 1,
      );
      if (artwork.dateDisplay != null) {
        details += 2 + textHeight(artwork.dateDisplay!,
          const TextStyle(fontSize: 12.5), bodyWidth,
        );
      }
      maxDetails = math.max(maxDetails, details);
    }
    final scaledMinimum = 460.0 + math.max(0.0, scaler.scale(1) - 1) * 300;
    final tileHeight = math.max(
      math.max(tileWidth / aspectRatio, scaledMinimum),
      maxDetails / 0.4 + margin.vertical,
    ).ceilToDouble();
    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      mainAxisExtent: tileHeight,
      crossAxisSpacing: spacing,
      mainAxisSpacing: spacing,
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasDirectImage = image != null && image!.canDisplayDirectly;
    final semaphore = image?.semaphoreColor ?? LicenseSemaphore.red;
    final licenseType = image?.licenseType ?? LicenseType.copyright;

    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: 2,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Artwork Image / Red placeholder banner
            Expanded(
              flex: 6,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (hasDirectImage)
                    SmartArtworkImage(
                      artworkId: artwork.id,
                      imageUrl: image!.thumbnailUrl ?? image!.imageUrl,
                      fallbackUrl: image!.imageUrl,
                      fit: BoxFit.cover,
                      cacheWidth: 600,
                      placeholderTitle: artwork.title,
                      placeholderArtist: artwork.artistName,
                    )
                  else
                    Container(
                      color: const Color(0xFF261D1D),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFC62828).withOpacity(0.18),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.shield_outlined, size: 28, color: Color(0xFFE57373)),
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Derechos Reservados',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Color(0xFFFFCDD2),
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Disponible para consultar en:\n${artwork.source.toUpperCase()}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white70, fontSize: 10.5, height: 1.3),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.white12,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    'Ver en web oficial',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                                  ),
                                ),
                                SizedBox(width: 4),
                                Icon(Icons.open_in_new_rounded, size: 10, color: Colors.white),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Both badges share the available width. At larger text
                  // scales they wrap onto separate lines instead of overlapping.
                  Positioned(
                    top: 10,
                    left: 10,
                    right: 10,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.7),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            artwork.source.toUpperCase(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        LicenseBadge(
                          semaphore: semaphore,
                          licenseType: licenseType,
                          attributionText: image?.attributionText,
                          officialSourceUrl: artwork.officialUrl,
                          institutionName: artwork.source.toUpperCase(),
                          compact: true,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Artwork Details
            Expanded(
              flex: 4,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Movement badge if available
                        if (artwork.department != null && artwork.department!.isNotEmpty)
                          Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.primary.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              artwork.department!,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                          ),
                        Text(
                          artwork.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            height: 1.25,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          artwork.artistName ?? 'Artista desconocido',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Theme.of(context).colorScheme.onSurface.withOpacity(0.85),
                          ),
                        ),
                        if (artwork.dateDisplay != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            artwork.dateDisplay!,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Theme.of(context).colorScheme.onSurface.withOpacity(0.6),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'Analizar con Panofsky',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Theme.of(context).colorScheme.primary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          Icons.arrow_forward_rounded,
                          size: 18,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
