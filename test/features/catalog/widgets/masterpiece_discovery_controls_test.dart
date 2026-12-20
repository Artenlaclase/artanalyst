import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_cubit.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_state.dart';
import 'package:art_analyst_app/features/catalog/views/widgets/restricted_artworks_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late CatalogLoaded loaded;

  setUp(() async {
    final cubit = CatalogCubit(repository: ArtworkRepository(enableRemoteBackend: false));
    addTearDown(cubit.close);
    await cubit.loadCatalog();
    loaded = cubit.state as CatalogLoaded;
  });

  void viewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> showCatalog(WidgetTester tester, {Size? size, double scale = 1}) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: MediaQuery(
        data: MediaQueryData(
          size: size ?? const Size(1600, 1000),
          textScaler: TextScaler.linear(scale),
        ),
        child: Column(children: [
          CatalogSectionSelector(loaded: loaded,
            onCatalog: () {}, onMuseums: () {}, onRestricted: () {}),
          Expanded(child: RestrictedArtworksView(
            artworks: loaded.restrictedArtworks,
            educationalArtworks: loaded.educationalArtworks,
            discoveryThreshold: 1,
          )),
        ]),
      ),
    )));
  }

  void expectCount(int count) {
    expect(find.text('Mostrando $count de 11 obras maestras'), findsOneWidget);
    expect(find.text('Catálogo (34)'), findsOneWidget);
    expect(find.text('Obras maestras (11)'), findsOneWidget);
    expect(find.text('Total registrado: 45 obras'), findsOneWidget);
  }

  Future<void> pick(WidgetTester tester, String key, String option) async {
    final button = find.byKey(ValueKey(key));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    expect(dialog, findsOneWidget);
    final choice = find.descendant(of: dialog, matching: find.text(option));
    final scrollable = find.descendant(of: dialog, matching: find.byType(Scrollable));
    await tester.scrollUntilVisible(choice, 120, scrollable: scrollable);
    await tester.ensureVisible(choice);
    await tester.pumpAndSettle();
    await tester.tap(choice);
    await tester.pumpAndSettle();
  }

  testWidgets('DEC-03-B.3: búsqueda en escritorio y contadores locales y globales', (tester) async {
    viewport(tester, const Size(1600, 1000));
    await showCatalog(tester);
    expectCount(11);
    final rightsInfo = find.text('Sobre los derechos de reproducción');
    await tester.tap(rightsInfo);
    await tester.pumpAndSettle();
    expect(find.textContaining('Una pintura antigua y su reproducción digital'), findsOneWidget);
    await tester.tap(rightsInfo);
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('masterpiece-search'));
    await tester.enterText(search, 'picasso');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expectCount(2);
    expect(find.text('Guernica'), findsOneWidget);
    expect(find.text(loaded.restrictedArtworks.single.title), findsNothing);
    await tester.enterText(search, 'dali');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expectCount(1);
    final dali = find.text('La persistencia de la memoria');
    expect(dali, findsOneWidget);
    await tester.ensureVisible(dali);
    await tester.pumpAndSettle();
    await tester.tap(dali);
    await tester.pumpAndSettle();
    expect(find.text('Países vinculados'), findsOneWidget);
    expect(find.text('España'), findsOneWidget);
    expect(find.text('Vanguardias europeas'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('masterpiece-reset')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('masterpiece-reset')));
    await tester.pumpAndSettle();
    expectCount(11);
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DEC-03-B.3: filtros combinados, estado sin resultados y restablecimiento', (tester) async {
    viewport(tester, const Size(1600, 1000));
    await showCatalog(tester);
    await pick(tester, 'masterpiece-filter-movement', 'Surrealismo');
    expectCount(4);
    await pick(tester, 'masterpiece-filter-context', 'Arte mexicano del siglo XX');
    expectCount(1);
    await pick(tester, 'masterpiece-filter-country', 'México');
    expectCount(1);
    expect(find.text('Y entonces vimos a la hija del Minotauro'), findsOneWidget);
    await pick(tester, 'masterpiece-filter-country', 'Chile');
    expectCount(0);
    expect(find.textContaining('No se encontraron obras maestras'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('masterpiece-reset')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('masterpiece-reset')));
    await tester.pumpAndSettle();
    expectCount(11);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DEC-03-B.3: filtros plegables y selector accesible con texto móvil ampliado', (tester) async {
    const size = Size(320, 760);
    viewport(tester, size);
    await showCatalog(tester, size: size, scale: 1.6);
    // El selector fijo conserva sus tres acciones; el área vertical se
    // desplaza de forma independiente. Evita confundir el scroll horizontal
    // interno del campo de texto con el de las fichas.
    final filters = find.text('Filtros de exploración');
    final vertical = find.byWidgetPredicate((widget) =>
      widget is Scrollable && widget.axisDirection == AxisDirection.down);
    await tester.scrollUntilVisible(filters, 160, scrollable: vertical);
    await tester.ensureVisible(filters);
    await tester.pumpAndSettle();
    await tester.tap(filters);
    await tester.pumpAndSettle();
    await pick(tester, 'masterpiece-filter-country', 'Chile');
    expectCount(1);
    final title = find.text('El vértigo de Eros');
    await tester.scrollUntilVisible(title, 160, scrollable: vertical);
    expect(title, findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
