import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:art_analyst_app/data/content/curated_artwork_introductions.dart';
import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_app/features/analysis/views/widgets/artwork_introduction_card.dart';

void main() {
  test('las 35 obras tienen una introducción propia y una pregunta', () async {
    final works = await ArtworkRepository(enableRemoteBackend: false).fetchArtworks();
    expect(works.length, 35);
    expect(curatedArtworkIntroductions.keys.toSet(), works.map((a) => a.id).toSet());
    expect(curatedArtworkIntroductions.values.map((a) => a.narrative).toSet().length, 35);
    for (final entry in curatedArtworkIntroductions.values) {
      expect(entry.narrative, isNotEmpty);
      expect(entry.question, endsWith('?'));
    }
  });
  testWidgets('introducción legible, desplegable y sin contenido inventado para IDs externos', (tester) async {
    Widget screen(String id) => MaterialApp(home: Scaffold(body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 320, child: SingleChildScrollView(child: ArtworkIntroductionCard(artworkId: id))),
    )));
    await tester.pumpWidget(screen('sp01-durero-1500'));
    await tester.pumpAndSettle();
    expect(find.text('Conoce la obra'), findsOneWidget);
    expect(find.text('Una imagen para el futuro'), findsOneWidget);
    expect(find.text('Antes de comenzar'), findsOneWidget);
    await tester.tap(find.text('Conoce la obra'));
    await tester.pumpAndSettle();
    expect(find.text('Antes de comenzar'), findsNothing);
    await tester.pumpWidget(screen('live-wiki-123'));
    await tester.pumpAndSettle();
    expect(find.text('Conoce la obra'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
