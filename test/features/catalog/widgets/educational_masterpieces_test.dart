import 'package:art_analyst_app/data/content/educational_masterpieces.dart';
import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_cubit.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_state.dart';
import 'package:art_analyst_app/features/catalog/views/widgets/educational_masterpiece_card.dart';
import 'package:art_analyst_app/features/catalog/views/widgets/restricted_artworks_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('DEC-03-B.2: diez fichas únicas, documentadas y sin duplicar el catálogo', () async {
    final repository = ArtworkRepository(enableRemoteBackend: false);
    final artworks = await repository.fetchArtworks();
    expect(artworks.length, 35);
    expect(educationalMasterpieces.length, 10);
    expect(educationalMasterpieces.map((e) => e.id).toSet(), hasLength(10));
    final identities = <String>{};
    for (final entry in educationalMasterpieces) {
      expect(entry.id, startsWith('edu-'));
      expect(identities.add('${entry.artist}|${entry.title}|${entry.date}'), isTrue);
      expect(artworks.any((a) => a.id == entry.id ||
        (a.artistName == entry.artist && a.title == entry.title)), isFalse);
      for (final url in [entry.consultationUrl, entry.rightsUrl]) {
        final uri = Uri.parse(url);
        expect(uri.scheme, 'https');
        expect(uri.host, isNotEmpty);
        expect(uri.userInfo, isEmpty);
      }
      for (final field in [
        entry.narrative, entry.preiconography, entry.iconography,
        entry.iconology, entry.observationHint, entry.corrective, entry.rightsNote,
      ]) {
        expect(field.trim(), isNotEmpty);
      }
    }
    expect(artworks.where((a) => a.title == 'El grito'), hasLength(1));
    expect(educationalMasterpieces.any((e) => e.title == 'El grito'), isFalse);
  });

  test('DEC-03-B.2: 34 + 11 = 45; no crea imágenes ni rutas para las diez fichas', () async {
    final cubit = CatalogCubit(repository: ArtworkRepository(enableRemoteBackend: false));
    addTearDown(cubit.close);
    await cubit.loadCatalog();
    final state = cubit.state as CatalogLoaded;
    expect(state.artworks, hasLength(35));
    expect(state.primaryImages, hasLength(35));
    expect(state.ordinaryRegisteredCount, 34);
    expect(state.masterpieceCount, 11);
    expect(state.totalRegisteredCount, 45);
    expect(state.restrictedArtworks, hasLength(1));
    expect(state.educationalArtworks, hasLength(10));
    for (final entry in state.educationalArtworks) {
      expect(state.findArtworkById(entry.id), isNull);
      expect(state.findImageById(entry.id), isNull);
    }
    cubit.loadMoreArtworks();
    cubit.search('Guernica');
    cubit.showRestrictedArtworks();
    expect((cubit.state as CatalogLoaded).catalogDisplayCount, 0);
    expect((cubit.state as CatalogLoaded).educationalArtworks, hasLength(10));
    cubit.setMuseumSearchMode(true);
    expect((cubit.state as CatalogLoaded).masterpieceCount, 11);
    cubit.setMuseumSearchMode(false);
    cubit.resetFilters();
    expect((cubit.state as CatalogLoaded).catalogDisplayCount, 34);
    expect((cubit.state as CatalogLoaded).totalRegisteredCount, 45);
  });

  testWidgets('DEC-03-B.2: sección contiene La Gioconda y las nuevas fichas', (tester) async {
    final cubit = CatalogCubit(repository: ArtworkRepository(enableRemoteBackend: false));
    addTearDown(cubit.close);
    await cubit.loadCatalog();
    final loaded = cubit.state as CatalogLoaded;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: RestrictedArtworksView(
      artworks: loaded.restrictedArtworks,
      educationalArtworks: loaded.educationalArtworks,
    ))));
    final vertical = find.byWidgetPredicate((widget) =>
      widget is Scrollable && widget.axisDirection == AxisDirection.down);
    final mona = find.text(loaded.restrictedArtworks.single.title);
    await tester.scrollUntilVisible(mona, 200, scrollable: vertical);
    expect(mona, findsOneWidget);
    final last = find.text(educationalMasterpieces.last.title);
    await tester.scrollUntilVisible(last, 300, scrollable: vertical);
    await tester.pumpAndSettle();
    expect(last, findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(find.text('Analizar con Panofsky'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DEC-03-B.2: ficha móvil desplegable, preguntas y enlaces sin imágenes', (tester) async {
    tester.view.physicalSize = const Size(320, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final entry = educationalMasterpieces.first;
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MediaQuery(
      data: const MediaQueryData(size: Size(320, 760), textScaler: TextScaler.linear(1.5)),
      child: ListView(children: [EducationalMasterpieceCard(entry: entry)]),
    ))));
    expect(find.text(entry.narrative), findsNothing);
    await tester.tap(find.text(entry.title));
    await tester.pumpAndSettle();
    expect(find.text(entry.narrative), findsOneWidget);
    expect(find.text(entry.preiconography), findsOneWidget);
    expect(find.text(entry.iconography), findsOneWidget);
    expect(find.text(entry.iconology), findsOneWidget);
    expect(find.text(entry.corrective), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(find.textContaining('Guardar'), findsNothing);
    final official = find.text(entry.consultationLabel);
    await tester.ensureVisible(official);
    await tester.pumpAndSettle();
    await tester.tap(official);
    await tester.pumpAndSettle();
    expect(copied, entry.consultationUrl);
    expect(find.byType(AlertDialog), findsOneWidget);
    // Cerrar el diálogo y comprobar el enlace de derechos.
    Navigator.of(tester.element(find.byType(AlertDialog))).pop();
    await tester.pumpAndSettle();
    final rights = find.text('Consultar referencia de derechos');
    await tester.ensureVisible(rights);
    await tester.pumpAndSettle();
    await tester.tap(rights);
    await tester.pumpAndSettle();
    expect(copied, entry.rightsUrl);
    expect(tester.takeException(), isNull);
  });
}
