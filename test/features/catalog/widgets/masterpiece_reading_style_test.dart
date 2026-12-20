import 'package:art_analyst_app/data/content/educational_masterpieces.dart';
import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_app/features/catalog/views/widgets/educational_masterpiece_card.dart';
import 'package:art_analyst_app/features/catalog/views/widgets/masterpiece_reading_style.dart';
import 'package:art_analyst_app/features/catalog/views/widgets/restricted_artworks_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void setViewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('DEC-03-B.2.1: escritorio limita ancho y diferencia títulos, preguntas y relato', (tester) async {
    setViewport(tester, const Size(1600, 1000));
    final entry = educationalMasterpieces.first;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: RestrictedArtworksView(
      artworks: const [],
      educationalArtworks: [entry],
    ))));
    final card = find.byType(Card);
    expect(card, findsOneWidget);
    expect(tester.getSize(card).width, lessThanOrEqualTo(960));
    expect(tester.getCenter(card).dx, closeTo(800, 1));
    await tester.tap(find.text(entry.title));
    await tester.pumpAndSettle();
    final title = tester.widget<Text>(find.text(entry.title));
    final narrative = tester.widget<Text>(find.text(entry.narrative));
    final question = tester.widget<Text>(find.text(entry.preiconography));
    expect(title.style!.fontSize!, greaterThan(narrative.style!.fontSize!));
    expect(narrative.style!.height!, greaterThanOrEqualTo(1.5));
    expect(question.style!.fontWeight, FontWeight.w600);
    expect(narrative.style!.fontWeight, FontWeight.w400);
    expect(find.byType(MasterpieceMetadata), findsOneWidget);
    expect(find.byWidgetPredicate((widget) =>
      widget is MasterpiecePanel && widget.kind == MasterpiecePanelKind.question),
      findsNWidgets(3));
    expect(find.byWidgetPredicate((widget) =>
      widget is MasterpiecePanel && widget.kind == MasterpiecePanelKind.hint),
      findsOneWidget);
    expect(find.byWidgetPredicate((widget) =>
      widget is MasterpiecePanel && widget.kind == MasterpiecePanelKind.rights),
      findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DEC-03-B.2.1: título largo y bloques completos en móvil oscuro con texto ampliado', (tester) async {
    const size = Size(320, 760);
    setViewport(tester, size);
    final entry = educationalMasterpieces.last;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      home: Scaffold(body: MediaQuery(
        data: const MediaQueryData(size: size, textScaler: TextScaler.linear(1.6)),
        child: ListView(children: [EducationalMasterpieceCard(entry: entry)]),
      )),
    ));
    await tester.tap(find.text(entry.title));
    await tester.pumpAndSettle();
    expect(find.text(entry.narrative), findsOneWidget);
    expect(find.text(entry.preiconography), findsOneWidget);
    expect(find.text(entry.iconography), findsOneWidget);
    expect(find.text(entry.iconology), findsOneWidget);
    expect(find.text(entry.observationHint), findsOneWidget);
    expect(find.text(entry.corrective), findsOneWidget);
    expect(find.text(entry.rightsNote), findsOneWidget);
    await tester.ensureVisible(find.text('Consultar referencia de derechos'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DEC-03-B.2.1: La Gioconda mantiene la advertencia al plegar, y recupera guía y enlace', (tester) async {
    const size = Size(360, 800);
    setViewport(tester, size);
    final repository = ArtworkRepository(enableRemoteBackend: false);
    final artwork = (await repository.fetchArtworks()).singleWhere(
      (a) => a.id == 'a4000000-0000-0000-0000-000000000004');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MediaQuery(
      data: const MediaQueryData(size: size, textScaler: TextScaler.linear(1.5)),
      child: RestrictedArtworksView(artworks: [artwork]),
    ))));
    final title = find.text(artwork.title);
    await tester.scrollUntilVisible(title, 240);
    await tester.ensureVisible(title);
    await tester.pumpAndSettle();
    expect(find.text('Consultar ficha oficial'), findsOneWidget);
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(find.text('Consultar ficha oficial'), findsNothing);
    expect(find.text('Reproducción no disponible en Analiza (semáforo rojo)'), findsOneWidget);
    await tester.ensureVisible(title);
    await tester.pumpAndSettle();
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(find.text('Consultar ficha oficial'), findsOneWidget);
    expect(find.text('3. Iconológico · ¿Cómo lo interpretas?'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
