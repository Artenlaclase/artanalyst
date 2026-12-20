import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_cubit.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_state.dart';
import 'package:art_analyst_app/features/catalog/views/widgets/catalog_discovery_controls.dart';
import 'package:art_analyst_app/features/catalog/views/widgets/restricted_artworks_view.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late CatalogCubit cubit;
  CatalogLoaded getState() => cubit.state as CatalogLoaded;

  setUp(() async {
    cubit = CatalogCubit(repository: ArtworkRepository(enableRemoteBackend: false));
    addTearDown(cubit.close);
    await cubit.loadCatalog();
  });

  void viewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> showControls(WidgetTester tester, Size size, {double scale = 1}) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
        child: BlocProvider.value(value: cubit,
          child: BlocBuilder<CatalogCubit, CatalogState>(
            builder: (context, state) {
              final loaded = state as CatalogLoaded;
              return ListView(padding: const EdgeInsets.all(16), children: [
                CatalogDiscoveryControls(loaded: loaded),
                for (final artwork in loaded.catalogDisplayPage)
                  Text(artwork.title),
              ]);
            },
          ),
        ),
      )),
    ));
  }

  Future<void> pick(WidgetTester tester, String key, String option) async {
    final button = find.byKey(ValueKey(key));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    final choice = find.descendant(of: dialog, matching: find.text(option));
    final scrollable = find.descendant(of: dialog, matching: find.byType(Scrollable));
    await tester.scrollUntilVisible(choice, 120, scrollable: scrollable);
    await tester.ensureVisible(choice);
    await tester.pumpAndSettle();
    await tester.tap(choice);
    await tester.pumpAndSettle();
  }

  testWidgets('DEC-03-B.4: búsqueda visible, contadores, filtros y limpieza en escritorio', (tester) async {
    const size = Size(1400, 900);
    viewport(tester, size);
    await showControls(tester, size);
    final search = find.byKey(const ValueKey('catalog-search'));
    expect(search, findsOneWidget);
    expect(find.text('Mostrando 6 de 34 resultados'), findsOneWidget);
    await tester.enterText(search, 'cezanne');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Mostrando 2 de 2 resultados'), findsOneWidget);
    await pick(tester, 'catalog-filter-movement', 'Postimpresionismo');
    await pick(tester, 'catalog-filter-country', 'España');
    expect(find.text('Mostrando 0 de 0 resultados'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('catalog-reset')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(find.text('Mostrando 6 de 34 resultados'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DEC-03-B.4: búsqueda visible y selectores plegables en móvil con texto ampliado', (tester) async {
    const size = Size(320, 760);
    viewport(tester, size);
    await showControls(tester, size, scale: 1.6);
    expect(find.byKey(const ValueKey('catalog-search')), findsOneWidget);
    await tester.tap(find.text('Filtros'));
    await tester.pumpAndSettle();
    await pick(tester, 'catalog-filter-artist', 'Vincent van Gogh');
    await pick(tester, 'catalog-filter-country', 'Países Bajos');
    expect(getState().catalogDisplayCount, 3);
    final count = find.byKey(const ValueKey('catalog-results-count'));
    await tester.ensureVisible(count);
    expect(find.text('Mostrando 3 de 3 resultados'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DEC-03-B.4: las 11 fichas se exploran sin controles adicionales', (tester) async {
    viewport(tester, const Size(1000, 800));
    final state = getState();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: RestrictedArtworksView(
      artworks: state.restrictedArtworks, educationalArtworks: state.educationalArtworks,
    ))));
    expect(find.byKey(const ValueKey('masterpiece-search')), findsNothing);
    expect(find.text(state.restrictedArtworks.single.title), findsOneWidget);
    expect(find.text('Sobre los derechos de reproducción'), findsOneWidget);
    final vertical = find.byWidgetPredicate((widget) =>
      widget is Scrollable && widget.axisDirection == AxisDirection.down);
    final last = find.text(state.educationalArtworks.last.title);
    await tester.scrollUntilVisible(last, 300, scrollable: vertical);
    expect(last, findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DEC-03-B.4: activación automática después de 30 fichas y limpieza al reducir', (tester) async {
    viewport(tester, const Size(1600, 1000));
    final state = getState();
    final extras = List.generate(20, (i) => Artwork(
      id: 'extra-$i', externalId: 'extra-$i', source: 'test',
      title: 'Ficha adicional $i',
    ));
    Future<void> show(int count) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: RestrictedArtworksView(
        artworks: [...state.restrictedArtworks, ...extras.take(count)],
        educationalArtworks: state.educationalArtworks,
      ))));
      await tester.pumpAndSettle();
    }
    final search = find.byKey(const ValueKey('masterpiece-search'));
    await show(19); // 11 + 19 = 30
    expect(search, findsNothing);
    await show(20); // 11 + 20 = 31
    expect(search, findsOneWidget);
    await tester.enterText(search, 'texto inexistente');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.textContaining('No se encontraron obras maestras'), findsOneWidget);
    await show(0);
    expect(search, findsNothing);
    expect(find.text(state.restrictedArtworks.single.title), findsOneWidget);
    await show(20);
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
