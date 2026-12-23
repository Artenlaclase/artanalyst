import '../access_catalog.dart';
import '../access_policy.dart';
import '../../features/catalog/cubit/catalog_state.dart';
import 'app_routes.dart';

/// A continuation is an artwork identifier, never a URL or an entitlement.
/// Only the current, unfiltered, licensed local catalogue can resolve it.
class CatalogueResume {
  static bool validId(String? value) => value != null &&
      value.length <= 128 && value == value.trim() &&
      RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(value);

  static String? fromUri(Uri uri) {
    final values = uri.queryParametersAll['obra'];
    if (values == null || values.length != 1 || !validId(values.single)) {
      return null;
    }
    return values.single;
  }

  static String account(String id, {bool register = false}) =>
      Uri(path: AppRoutes.account, queryParameters: {
        if (validId(id)) 'obra': id,
        if (register && validId(id)) 'modo': 'registro',
      }).toString();

  static String? destination(CatalogState state, String? id) {
    if (state is! CatalogLoaded || !validId(id)) return null;
    final matches = state.artworks.where((a) => a.id == id).toList();
    if (matches.length != 1) return null;
    final artwork = matches.single;
    final classified = const AccessCatalog().classify(
      state, artwork, state.primaryImages[artwork.id],
    );
    return classified.scope == AnalysisScope.catalog
        ? AppRoutes.artwork(artwork) : null;
  }
}
