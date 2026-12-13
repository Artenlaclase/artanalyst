import '../models/license_type.dart';
import 'attribution_formatter.dart';

/// Evaluation result detailing semaphore color, resolved license, attribution, and display policy.
class LicenseEvaluationResult {
  final LicenseSemaphore semaphore;
  final LicenseType licenseType;
  final String? attributionText;
  final bool isWorldwide;
  final bool canDisplayImage;
  final String legalReason;
  final String? officialSourceUrl;

  const LicenseEvaluationResult({
    required this.semaphore,
    required this.licenseType,
    this.attributionText,
    required this.isWorldwide,
    required this.canDisplayImage,
    required this.legalReason,
    this.officialSourceUrl,
  });

  Map<String, dynamic> toJson() {
    return {
      'semaphore': semaphore.code,
      'license_type': licenseType.code,
      'attribution_text': attributionText,
      'is_worldwide': isWorldwide,
      'can_display_image': canDisplayImage,
      'legal_reason': legalReason,
      'official_source_url': officialSourceUrl,
    };
  }
}

/// Evaluates the rights metadata of a digital reproduction.
/// The semaphore is an internal publication policy, not a legal certificate.
class LicenseEvaluator {
  static LicenseEvaluationResult evaluate({
    required String source,
    String? rawLicenseUri,
    String? rawLicenseText,
    bool isOpenAccessFlag = false,
    bool? isWorldwideFlag,
    String? jurisdictionConstraint,
    required String title,
    String? artistName,
    required String institution,
    String? officialSourceUrl,
  }) {
    final sourceId = source.trim().toLowerCase();
    final uriText = (rawLicenseUri ?? '').trim();
    final text = (rawLicenseText ?? '').trim();
    final jurisdiction = (jurisdictionConstraint ?? '').trim().toLowerCase();
    final uriType = LicenseType.fromUri(uriText);
    var textType = LicenseType.fromCode(text);
    // Explicit rights-reserved statements, including a named rights holder.
    if (RegExp(r'^(all rights reserved|tous droits réservés|derechos reservados|copyright)(?:$|\s|[:©-])',
            caseSensitive: false).hasMatch(text)) {
      textType = LicenseType.copyright;
    }
    final type = uriType != LicenseType.unknown ? uriType : textType;

    LicenseEvaluationResult blocked(String reason, [LicenseType license = LicenseType.unknown]) {
      return LicenseEvaluationResult(
        semaphore: LicenseSemaphore.red,
        licenseType: license,
        isWorldwide: false,
        canDisplayImage: false,
        legalReason: reason,
        officialSourceUrl: officialSourceUrl,
      );
    }

    if (isWorldwideFlag == false ||
        (jurisdiction.isNotEmpty && jurisdiction != 'worldwide' && jurisdiction != 'global')) {
      return blocked('Reproducción limitada territorialmente o sin alcance mundial acreditado.', type);
    }
    if (uriText.isNotEmpty && uriType == LicenseType.unknown) {
      return blocked('URI de licencia no reconocida por la política actual.', textType == LicenseType.copyright ? textType : LicenseType.unknown);
    }
    if (text.isNotEmpty && textType == LicenseType.unknown) {
      return blocked('Texto de licencia no reconocido o ambiguo.');
    }
    if (uriType != LicenseType.unknown && textType != LicenseType.unknown && uriType != textType) {
      return blocked('Metadatos de licencia contradictorios.');
    }
    if (type == LicenseType.copyright) {
      return blocked('La fuente declara derechos reservados.', type);
    }
    if (type.semaphore == LicenseSemaphore.red && type != LicenseType.unknown) {
      return blocked('La licencia ${type.name} queda fuera de la política de publicación de Analiza.', type);
    }

    // Keep the existing source-specific publication policy.
    final trustedMuseums = <String, String>{
      'met': 'The Metropolitan Museum of Art (Open Access)',
      'cleveland': 'Cleveland Museum of Art (Open Access)',
      'getty': 'J. Paul Getty Museum (Open Content Program)',
      'smithsonian': 'Smithsonian Open Access',
    };
    var resolved = type;
    var creditInstitution = institution;
    if (trustedMuseums.containsKey(sourceId)) {
      if (!isOpenAccessFlag || (type != LicenseType.unknown && type != LicenseType.cc0)) {
        return blocked('La fuente no acredita Open Access CC0 compatible.', type);
      }
      resolved = LicenseType.cc0;
      creditInstitution = trustedMuseums[sourceId]!;
    } else if (sourceId == 'wikimedia' || sourceId == 'europeana') {
      // Preserve the existing stricter aggregator policy (CC0/PDM only).
      if (uriType != LicenseType.cc0 && uriType != LicenseType.publicDomainMark) {
        return blocked('Analiza exige una URI explícita CC0 o PDM en agregadores.', type);
      }
      creditInstitution = sourceId == 'wikimedia' ? 'Wikimedia Commons' : 'Europeana';
    }
    if (resolved == LicenseType.publicDomainMark &&
        (uriType != LicenseType.publicDomainMark || isWorldwideFlag != true)) {
      return blocked('Dominio público mundial no acreditado mediante URI y alcance explícito.', resolved);
    }
    if (resolved == LicenseType.unknown) {
      return blocked('Licencia no especificada o insuficientemente acreditada.');
    }
    if (resolved == LicenseType.ccBy || resolved == LicenseType.ccBySa) {
      // The model stores version 4.0; do not invent a version for raw labels.
      if (uriType != resolved && !text.endsWith('4.0')) {
        return blocked('Versión de licencia Creative Commons no acreditada.', resolved);
      }
    }
    return LicenseEvaluationResult(
      semaphore: resolved.semaphore,
      licenseType: resolved,
      attributionText: AttributionFormatter.format(
        title: title,
        artistName: artistName,
        institution: creditInstitution,
        licenseType: resolved,
        officialSourceUrl: officialSourceUrl,
      ),
      isWorldwide: resolved == LicenseType.publicDomainMark ? isWorldwideFlag == true : true,
      canDisplayImage: true,
      legalReason: 'Metadatos compatibles con la política de publicación: ${resolved.name}.',
      officialSourceUrl: officialSourceUrl,
    );
  }
}
