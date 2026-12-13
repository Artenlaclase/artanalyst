import 'package:art_analyst_app/core/widgets/smart_artwork_image.dart';
import 'package:art_analyst_app/features/analysis/views/widgets/composition_overlay.dart';
import 'package:art_analyst_app/features/analysis/views/widgets/panofsky_stepper.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const sampleGuides = <AnalysisGuide>[
    AnalysisGuide(
      id: 'g-durero-1',
      artworkId: 'sp01-durero-1500',
      level: PanofskyLevel.formal,
      prompt: 'Pregunta formal determinista sobre simetría axial de Durero.',
      modelAnswer: 'Respuesta modelo curada de visión lineal y forma cerrada.',
      hints: <String>['Observa la simetría piramidal.'],
      orderIndex: 1,
    ),
    AnalysisGuide(
      id: 'g-durero-2',
      artworkId: 'sp01-durero-1500',
      level: PanofskyLevel.iconographic,
      prompt: 'Pregunta iconográfica determinista.',
      modelAnswer: 'Respuesta modelo iconográfica curada.',
      orderIndex: 2,
    ),
    AnalysisGuide(
      id: 'g-durero-3',
      artworkId: 'sp01-durero-1500',
      level: PanofskyLevel.iconological,
      prompt: 'Pregunta iconológica determinista.',
      modelAnswer: 'Respuesta modelo iconológica curada.',
      orderIndex: 3,
    ),
  ];

  group('Componentes visuales existentes (datos locales deterministas)', () {
    testWidgets(
      'SmartArtworkImage construye placeholder local sin consultas de red cuando no hay URL',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 320,
                height: 240,
                child: SmartArtworkImage(
                  placeholderTitle: 'Autorretrato a los 28 años',
                  placeholderArtist: 'Alberto Durero',
                ),
              ),
            ),
          ),
        );

        expect(find.text('Autorretrato a los 28 años'), findsOneWidget);
        expect(find.text('Alberto Durero'), findsOneWidget);
        expect(find.byIcon(Icons.palette_rounded), findsOneWidget);
      },
    );

    testWidgets(
      'CompositionOverlay construye lienzo geométrico CustomPaint correctamente',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: CompositionOverlay(
                  showThirds: true,
                  showDiagonals: true,
                  showGoldenRatio: true,
                ),
              ),
            ),
          ),
        );

        expect(find.byType(CompositionOverlay), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(CompositionOverlay),
            matching: find.byType(CustomPaint),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'PanofskyStepper renderiza niveles, asistente Wölfflin, Paso 4 y revela respuesta modelo',
      (WidgetTester tester) async {
        PanofskyLevel? savedLevel;
        String? savedResponse;
        bool? savedCompleted;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: PanofskyStepper(
                  guides: sampleGuides,
                  initialProgress: const <UserAnalysisProgress>[],
                  onSaveProgress: (PanofskyLevel level, String response, bool isCompleted) {
                    savedLevel = level;
                    savedResponse = response;
                    savedCompleted = isCompleted;
                  },
                ),
              ),
            ),
          ),
        );

        expect(find.byType(Stepper), findsOneWidget);
        expect(
          find.text('Pregunta formal determinista sobre simetría axial de Durero.'),
          findsOneWidget,
        );
        expect(
          find.text('Esquema óptico de Wölfflin (5 pares contrapuestos)'),
          findsOneWidget,
        );
        expect(
          find.text('Paso 4: Verificación Histórica (Principios Correctivos)'),
          findsOneWidget,
        );
        expect(
          find.text('Respuesta modelo curada de visión lineal y forma cerrada.'),
          findsNothing,
        );

        await tester.enterText(
          find.byType(TextField).first,
          'Observo simetría axial estricta y contorno lineal preciso.',
        );
        await tester.tap(find.text('Comparar con respuesta modelo').first);
        await tester.pump();

        expect(savedLevel, PanofskyLevel.formal);
        expect(
          savedResponse,
          'Observo simetría axial estricta y contorno lineal preciso.',
        );
        expect(savedCompleted, isTrue);
        expect(
          find.text('Respuesta modelo curada de visión lineal y forma cerrada.'),
          findsOneWidget,
        );
      },
    );
  });
}
