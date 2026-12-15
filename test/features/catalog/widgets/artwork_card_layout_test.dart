import 'package:art_analyst_app/features/catalog/views/widgets/artwork_card.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const longArtwork = Artwork(
  id: 'layout-regression', externalId: 'layout-regression', source: 'wikimedia',
  title: 'Retrato de una dama junto a la ventana con un abanico',
  artistName: 'Alfredo Valenzuela Puelma',
  department: 'Reproducciones agrupadas',
  dateDisplay: 'Entre 1885 y 1887 o entre 1895 y 1898',
);
const missingArtwork = Artwork(
  id: 'layout-restricted', externalId: 'layout-restricted', source: 'louvre',
  title: 'La Gioconda', artistName: 'Leonardo da Vinci',
  dateDisplay: 'Fecha de creación no verificada',
);
const eligible = ArtworkImage(
  id: 'layout-image', artworkId: 'layout-regression', imageUrl: '',
  licenseType: LicenseType.publicDomainMark,
  semaphoreColor: LicenseSemaphore.green,
);

Future<void> checkLayout(WidgetTester tester, double width, double scale,
    int expectedColumns) async {
  await tester.binding.setSurfaceSize(Size(width, 1100));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  var taps = 0;
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(useMaterial3: true),
    home: Scaffold(body: Builder(builder: (context) {
      return MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: LayoutBuilder(builder: (context, constraints) {
          const artworks = [longArtwork, missingArtwork];
          return GridView.builder(
            padding: EdgeInsets.zero,
            gridDelegate: ArtworkCard.gridDelegate(context,
              availableWidth: constraints.maxWidth, artworks: artworks),
            itemCount: artworks.length,
            itemBuilder: (context, index) => ArtworkCard(
              artwork: artworks[index], image: index == 0 ? eligible : null,
              onTap: () => taps++,
            ),
          );
        }),
      );
    })),
  ));
  await tester.pumpAndSettle();
  final grid = tester.widget<GridView>(find.byType(GridView));
  final delegate = grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
  expect(delegate.crossAxisCount, expectedColumns);
  expect(delegate.mainAxisExtent, greaterThanOrEqualTo(460));
  expect(tester.takeException(), isNull);
  expect(find.text(longArtwork.dateDisplay!), findsOneWidget);
  final action = find.text('Analizar con Panofsky').first;
  await tester.ensureVisible(action);
  await tester.pumpAndSettle();
  final card = find.byType(ArtworkCard).first;
  expect(tester.getRect(card).contains(tester.getCenter(action)), isTrue);
  await tester.tap(action);
  await tester.pumpAndSettle();
  expect(taps, 1);
  expect(tester.takeException(), isNull);

  // The restricted card was the source of the horizontal RenderFlex error.
  // Exercise it explicitly, even when it starts below the viewport.
  final officialLabel = find.text('Ver en web oficial');
  await tester.scrollUntilVisible(officialLabel, 200,
      scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
  expect(officialLabel, findsOneWidget);
  final restricted = find.ancestor(of: officialLabel,
      matching: find.byType(ArtworkCard));
  final cardRect = tester.getRect(restricted);
  final officialRect = tester.getRect(officialLabel);
  expect(officialRect.left, greaterThanOrEqualTo(cardRect.left));
  expect(officialRect.right, lessThanOrEqualTo(cardRect.right));
  final source = find.descendant(of: restricted, matching: find.text('LOUVRE'));
  final license = find.descendant(of: restricted, matching: find.text('COPYRIGHT'));
  expect(source, findsOneWidget);
  expect(license, findsOneWidget);
  expect(tester.getRect(source).overlaps(tester.getRect(license)), isFalse);
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('UX-08: cuatro columnas cerca del ancho que desbordaba', (tester) async {
    await checkLayout(tester, 1210, 1, 4);
  });
  testWidgets('UX-08: tres columnas reservan espacio para las fechas', (tester) async {
    await checkLayout(tester, 860, 1.2, 3);
  });
  testWidgets('UX-08: móvil con texto ampliado conserva acción y fecha', (tester) async {
    await checkLayout(tester, 320, 1.8, 1);
  });
  testWidgets('UX-08: dos columnas en el umbral estrecho', (tester) async {
    await checkLayout(tester, 560, 1.2, 2);
  });
}
