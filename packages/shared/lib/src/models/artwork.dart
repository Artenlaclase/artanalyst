import 'artwork_slug.dart';

/// Representation of an artwork metadata record in ArtAnalyst.
class Artwork {
  final String id;
  final String externalId;
  final String source; // 'met', 'cleveland', 'getty', 'smithsonian', 'louvre', 'wikimedia'
  final String title;
  final String? slug;
  final String? artistName;
  final String? dateDisplay;
  final String? medium;
  final String? dimensions;
  final String? description;
  final String metadataLicense;
  final String? officialUrl;
  final String? culture;
  final String? department;

  const Artwork({
    required this.id,
    required this.externalId,
    required this.source,
    required this.title,
    this.slug,
    this.artistName,
    this.dateDisplay,
    this.medium,
    this.dimensions,
    this.description,
    this.metadataLicense = 'CC0',
    this.officialUrl,
    this.culture,
    this.department,
  });

  static String? curatedSlugForId(String id) => curatedArtworkSlugs[id];

  static String? curatedIdForSlug(String slug) {
    for (final entry in curatedArtworkSlugs.entries) {
      if (entry.value == slug) return entry.key;
    }
    return null;
  }

  static String? wikiPageIdForRoute(String value) => wikimediaPageIdFromRoute(value);

  /// Curated aliases take precedence to preserve published links. Remote
  /// Wikimedia files carry the exact page ID independently of the title.
  String get effectiveSlug {
    final curated = curatedSlugForId(id);
    if (curated != null) return curated;
    final pageId = wikimediaPageIdFromRoute(id);
    if (source == 'wikimedia' && pageId != null && externalId == pageId) {
      final prefix = humanSlug(title);
      return '$prefix--wiki-$pageId';
    }
    final stored = slug;
    if (stored != null && validCuratedSlug(stored)) return stored;
    // An unclassified future record can still be opened using its ID.
    // Register a stable slug before including it in a public sitemap.
    return id;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'external_id': externalId,
      'source': source,
      'title': title,
      if (slug != null) 'slug': slug,
      'artist_name': artistName,
      'date_display': dateDisplay,
      'medium': medium,
      'dimensions': dimensions,
      'description': description,
      'metadata_license': metadataLicense,
      'official_url': officialUrl,
      'culture': culture,
      'department': department,
    };
  }

  factory Artwork.fromJson(Map<String, dynamic> json) {
    return Artwork(
      id: json['id'] as String,
      externalId: json['external_id'] as String,
      source: json['source'] as String,
      title: json['title'] as String,
      slug: json['slug'] as String?,
      artistName: json['artist_name'] as String?,
      dateDisplay: json['date_display'] as String?,
      medium: json['medium'] as String?,
      dimensions: json['dimensions'] as String?,
      description: json['description'] as String?,
      metadataLicense: (json['metadata_license'] as String?) ?? 'CC0',
      officialUrl: json['official_url'] as String?,
      culture: json['culture'] as String?,
      department: json['department'] as String?,
    );
  }

  Artwork copyWith({
    String? id,
    String? externalId,
    String? source,
    String? title,
    String? slug,
    String? artistName,
    String? dateDisplay,
    String? medium,
    String? dimensions,
    String? description,
    String? metadataLicense,
    String? officialUrl,
    String? culture,
    String? department,
  }) {
    return Artwork(
      id: id ?? this.id,
      externalId: externalId ?? this.externalId,
      source: source ?? this.source,
      title: title ?? this.title,
      slug: slug ?? this.slug,
      artistName: artistName ?? this.artistName,
      dateDisplay: dateDisplay ?? this.dateDisplay,
      medium: medium ?? this.medium,
      dimensions: dimensions ?? this.dimensions,
      description: description ?? this.description,
      metadataLicense: metadataLicense ?? this.metadataLicense,
      officialUrl: officialUrl ?? this.officialUrl,
      culture: culture ?? this.culture,
      department: department ?? this.department,
    );
  }
}
