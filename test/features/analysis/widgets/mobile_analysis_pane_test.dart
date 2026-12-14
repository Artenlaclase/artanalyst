import 'package:art_analyst_app/features/analysis/views/widgets/mobile_analysis_pane.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget screen({double height = 600, bool canDisplay = true, VoidCallback? onExpand}) {
    return MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 320,
            height: height,
            child: MobileAnalysisPane(
              preview: const Center(child: Text('Referencia de prueba')),
              guide: const Column(children: [
                TextField(key: ValueKey('response')),
                SizedBox(height: 850),
                Text('Fin de la guía'),
              ]),
              canDisplay: canDisplay,
              onExpand: onExpand ?? () {},
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('la referencia queda fija al desplazar las preguntas', (tester) async {
    await tester.pumpWidget(screen());
    final image = find.byKey(const ValueKey('mobile-reference'));
    final before = tester.getTopLeft(image);
    await tester.drag(find.byKey(const ValueKey('mobile-guide-scroll')), const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(image), before);
    expect(find.text('Referencia de prueba'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('altura reducida conserva imagen y campo sin desbordar', (tester) async {
    await tester.pumpWidget(screen(height: 230));
    expect(find.byKey(const ValueKey('mobile-reference')), findsOneWidget);
    expect(find.byKey(const ValueKey('response')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ampliar conserva el texto de la guía al reconstruir', (tester) async {
    var opened = 0;
    await tester.pumpWidget(screen(onExpand: () => opened++));
    await tester.enterText(find.byKey(const ValueKey('response')), 'Mi observación');
    await tester.tap(find.text('Ampliar'));
    await tester.pump();
    expect(opened, 1);
    await tester.pumpWidget(screen(onExpand: () => opened++));
    expect(find.text('Mi observación'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reproducción restringida ofrece ficha y no ampliar', (tester) async {
    await tester.pumpWidget(screen(canDisplay: false));
    expect(find.text('Ver ficha'), findsOneWidget);
    expect(find.text('Ampliar'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
