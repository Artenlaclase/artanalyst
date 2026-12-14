import 'package:art_analyst_app/features/catalog/cubit/catalog_state.dart';
import 'package:art_analyst_app/features/catalog/views/widgets/museum_discovery_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const initial = CatalogLoaded(artworks: [], primaryImages: {});

Future<void> showExplorer(WidgetTester tester, CatalogLoaded loaded,
    List<String> queries) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: MuseumDiscoverySelector(
    currentQuery: loaded.lastRemoteQuery,
    busy: loaded.isSearchingRemote,
    onSelectQuery: queries.add,
  ))));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('seleccion de artista requiere confirmacion explicita', (tester) async {
    final queries = <String>[];
    await showExplorer(tester, initial, queries);
    final artist = find.byKey(const ValueKey('museum-artist'));
    await tester.tap(artist);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pedro Lira').last);
    await tester.pumpAndSettle();
    expect(queries, isEmpty);
    final explore = find.byKey(const ValueKey('museum-explore'));
    await tester.ensureVisible(explore);
    await tester.tap(explore);
    expect(queries, ['Pedro Lira']);
  });

  testWidgets('restaura artista y categoria; cambiar categoria limpia artista', (tester) async {
    final queries = <String>[];
    await showExplorer(tester, initial.copyWith(lastRemoteQuery: 'Sandro Botticelli'), queries);
    final category = find.byKey(const ValueKey('museum-category'));
    final artist = find.byKey(const ValueKey('museum-artist'));
    expect(tester.widget<DropdownButton<int>>(category).value, 1);
    expect(tester.widget<DropdownButton<String>>(artist).value, 'Sandro Botticelli');
    await tester.tap(category);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Barroco').last);
    await tester.pumpAndSettle();
    expect(tester.widget<DropdownButton<String>>(artist).value, isNull);
    expect(queries, isEmpty);
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('museum-explore'))).onPressed, isNull);
  });

  testWidgets('modo genero conserva clave de consulta original', (tester) async {
    final queries = <String>[];
    await showExplorer(tester, initial, queries);
    await tester.tap(find.byKey(const ValueKey('museum-mode-theme')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('museum-theme')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paisajes').last);
    await tester.pumpAndSettle();
    expect(queries, isEmpty);
    final explore = find.byKey(const ValueKey('museum-explore'));
    await tester.ensureVisible(explore);
    await tester.tap(explore);
    expect(queries, ['Landscape painting']);
  });

  testWidgets('durante consulta no permite lanzar otra; ancho movil sin overflow', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final queries = <String>[];
    await showExplorer(tester, initial, queries);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MuseumDiscoverySelector(
      currentQuery: 'Pedro Lira',
      busy: true,
      onSelectQuery: queries.add,
      ))));
    await tester.pump();
    final explore = find.byKey(const ValueKey('museum-explore'));
    await tester.ensureVisible(explore);
    expect(tester.widget<FilledButton>(explore).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });
}
