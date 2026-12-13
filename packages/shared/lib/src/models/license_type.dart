/// Traffic light colors for intellectual property and digital reproduction rights.
enum LicenseSemaphore {
  /// Dominio público explícito o CC0.
  /// La institución renunció a los derechos de la reproducción digital.
  /// Se puede mostrar, descargar y reutilizar sin restricciones.
  green('G', 'Dominio Público / CC0', 'Uso libre y descarga permitida'),

  /// Creative Commons con atribución (CC BY, CC BY-SA, etc.).
  /// Se muestra con atribución automática visible.
  yellow('Y', 'Creative Commons', 'Requiere atribución obligatoria'),

  /// Derechos reservados o reproducción con copyright.
  /// No se muestra la imagen en la app; enlace a la fuente oficial.
  red('R', 'Uso restringido o no verificado', 'Solo consulta en fuente oficial');

  final String code;
  final String label;
  final String description;

  const LicenseSemaphore(this.code, this.label, this.description);

  static LicenseSemaphore fromCode(String code) {
    switch (code.toUpperCase()) {
      case 'G':
      case 'GREEN':
        return LicenseSemaphore.green;
      case 'Y':
      case 'YELLOW':
        return LicenseSemaphore.yellow;
      case 'R':
      case 'RED':
      default:
        return LicenseSemaphore.red;
    }
  }
}

/// Normalized canonical license types
enum LicenseType {
  cc0(
    code: 'CC0',
    name: 'Creative Commons Zero (CC0 1.0)',
    uri: 'https://creativecommons.org/publicdomain/zero/1.0/',
    semaphore: LicenseSemaphore.green,
    allowsCommercialUse: true,
    allowsDerivatives: true,
    requiresAttribution: false,
    requiresShareAlike: false,
  ),
  publicDomainMark(
    code: 'PD',
    name: 'Public Domain Mark 1.0',
    uri: 'https://creativecommons.org/publicdomain/mark/1.0/',
    semaphore: LicenseSemaphore.green,
    allowsCommercialUse: true,
    allowsDerivatives: true,
    requiresAttribution: false,
    requiresShareAlike: false,
  ),
  ccBy(
    code: 'CC_BY',
    name: 'Creative Commons Attribution (CC BY 4.0)',
    uri: 'https://creativecommons.org/licenses/by/4.0/',
    semaphore: LicenseSemaphore.yellow,
    allowsCommercialUse: true,
    allowsDerivatives: true,
    requiresAttribution: true,
    requiresShareAlike: false,
  ),
  ccBySa(
    code: 'CC_BY_SA',
    name: 'Creative Commons Attribution-ShareAlike (CC BY-SA 4.0)',
    uri: 'https://creativecommons.org/licenses/by-sa/4.0/',
    semaphore: LicenseSemaphore.yellow,
    allowsCommercialUse: true,
    allowsDerivatives: true,
    requiresAttribution: true,
    requiresShareAlike: true,
  ),
  ccByNc(
    code: 'CC_BY_NC',
    name: 'Creative Commons CC BY-NC 4.0',
    uri: 'https://creativecommons.org/licenses/by-nc/4.0/',
    semaphore: LicenseSemaphore.red,
    allowsCommercialUse: false,
    allowsDerivatives: true,
    requiresAttribution: true,
    requiresShareAlike: false,
  ),
  ccByNd(
    code: 'CC_BY_ND',
    name: 'Creative Commons CC BY-ND 4.0',
    uri: 'https://creativecommons.org/licenses/by-nd/4.0/',
    semaphore: LicenseSemaphore.red,
    allowsCommercialUse: true,
    allowsDerivatives: false,
    requiresAttribution: true,
    requiresShareAlike: false,
  ),
  ccByNcSa(
    code: 'CC_BY_NC_SA',
    name: 'Creative Commons CC BY-NC-SA 4.0',
    uri: 'https://creativecommons.org/licenses/by-nc-sa/4.0/',
    semaphore: LicenseSemaphore.red,
    allowsCommercialUse: false,
    allowsDerivatives: true,
    requiresAttribution: true,
    requiresShareAlike: true,
  ),
  ccByNcNd(
    code: 'CC_BY_NC_ND',
    name: 'Creative Commons CC BY-NC-ND 4.0',
    uri: 'https://creativecommons.org/licenses/by-nc-nd/4.0/',
    semaphore: LicenseSemaphore.red,
    allowsCommercialUse: false,
    allowsDerivatives: false,
    requiresAttribution: true,
    requiresShareAlike: false,
  ),
  copyright(
    code: 'COPYRIGHT',
    name: 'Todos los derechos reservados',
    uri: '',
    semaphore: LicenseSemaphore.red,
    allowsCommercialUse: false,
    allowsDerivatives: false,
    requiresAttribution: true,
    requiresShareAlike: false,
  ),
  unknown(
    code: 'UNKNOWN',
    name: 'Licencia no especificada o ambigua',
    uri: '',
    semaphore: LicenseSemaphore.red,
    allowsCommercialUse: false,
    allowsDerivatives: false,
    requiresAttribution: true,
    requiresShareAlike: false,
  );

  final String code;
  final String name;
  final String uri;
  final LicenseSemaphore semaphore;
  final bool allowsCommercialUse;
  final bool allowsDerivatives;
  final bool requiresAttribution;
  final bool requiresShareAlike;

  const LicenseType({
    required this.code,
    required this.name,
    required this.uri,
    required this.semaphore,
    required this.allowsCommercialUse,
    required this.allowsDerivatives,
    required this.requiresAttribution,
    required this.requiresShareAlike,
  });

  /// Recognizes complete codes and explicit aliases, never substrings.
  static LicenseType fromCode(String? code) {
    final normalized = (code ?? '').trim().toUpperCase()
        .replaceAll(RegExp(r'[\s_-]+'), '_');
    for (final type in LicenseType.values) {
      if (type.code == normalized) return type;
    }
    switch (normalized) {
      case 'CC0_1.0':
      case 'CC0_1.0_UNIVERSAL':
      case 'OPEN_CONTENT_PROGRAM_(CC0)':
        return LicenseType.cc0;
      case 'PDM':
      case 'PUBLIC_DOMAIN':
      case 'PUBLIC_DOMAIN_MARK':
      case 'PUBLIC_DOMAIN_MARK_1.0':
        return LicenseType.publicDomainMark;
      case 'ALL_RIGHTS_RESERVED':
      case 'DERECHOS_RESERVADOS':
      case 'TOUS_DROITS_RÉSERVÉS':
        return LicenseType.copyright;
      default:
        // Only the version represented by the current model is recognized.
        if (normalized.endsWith('_4.0')) {
          final base = normalized.substring(0, normalized.length - 4);
          for (final type in LicenseType.values) {
            if (type.code.startsWith('CC_BY') && type.code == base) return type;
          }
        }
        return LicenseType.unknown;
    }
  }

  /// Accepts only exact canonical Creative Commons URLs (HTTP/HTTPS).
  /// Other versions and jurisdiction-specific licenses require review.
  static LicenseType fromUri(String? value) {
    final uri = Uri.tryParse((value ?? '').trim());
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host != 'creativecommons.org' ||
        uri.userInfo.isNotEmpty || uri.hasPort ||
        uri.hasQuery || uri.hasFragment) {
      return LicenseType.unknown;
    }
    final path = uri.path.endsWith('/') ? uri.path : '${uri.path}/';
    for (final type in LicenseType.values) {
      if (type.uri.isNotEmpty && Uri.parse(type.uri).path == path) return type;
    }
    return LicenseType.unknown;
  }
}
