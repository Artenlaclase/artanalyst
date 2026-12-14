import 'dart:convert';
import 'package:art_analyst_app/features/analysis/views/widgets/worked_example_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Imagen local diminuta: las pruebas no consultan Wikimedia.
  final provider = MemoryImage(base64Decode('iVBORw0KGgoAAAANSUhEUgAAACkAAAA5CAIAAAAk1JU6AAAANklEQVR4nO3NQQEAAAQEMMTRW08x7rMVWN9uhUwqdrvdbrfb7Xa73W632+12u91ut9vtdrsDHhyMAWtO6QSiAAAAAElFTkSuQmCC'));
  Future<void> load(WidgetTester tester, {Size size = const Size(390, 844)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: WorkedExampleView(imageProvider: provider)));
    await tester.pump();
  }

  testWidgets('ejemplo formal muestra pregunta y respuesta de ejemplo; modelo se revela', (tester) async {
    await load(tester);
    expect(find.text('Descripción preiconográfica'), findsOneWidget);
    expect(find.text('Respuesta de ejemplo'), findsOneWidget);
    expect(find.text('Respuesta modelo fundamentada'), findsNothing);
    final toggle = find.byKey(const ValueKey('worked-example-model-toggle'));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pump();
    expect(find.text('Respuesta modelo fundamentada'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('los cuatro niveles tienen contenido distinto y modelo no se arrastra', (tester) async {
    await load(tester, size: const Size(1100, 850));
    final toggle = find.byKey(const ValueKey('worked-example-model-toggle'));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pump();
    for (final pair in [
      ['2. Iconográfico', 'Identificación de temas y convenciones'],
      ['3. Iconológico', 'Interpretación cultural e histórica'],
      ['4. Verificación', 'Principios correctivos y reflexión'],
    ]) {
      final chip = find.text(pair[0]);
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pump();
      expect(find.text(pair[1]), findsOneWidget);
      expect(find.text('Respuesta modelo fundamentada'), findsNothing);
    }
    expect(find.text('Volver a mi análisis'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Wölfflin y evidencias se pueden controlar en pantalla estrecha', (tester) async {
    await load(tester, size: const Size(320, 640));
    final evidence = find.byType(SwitchListTile);
    await tester.ensureVisible(evidence);
    await tester.tap(evidence);
    await tester.pump();
    expect(tester.widget<SwitchListTile>(evidence).value, isFalse);
    final wolfflin = find.text('Los cinco pares de Wölfflin');
    await tester.ensureVisible(wolfflin);
    await tester.tap(wolfflin);
    await tester.pumpAndSettle();
    expect(find.textContaining('Claridad absoluta / relativa'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fuentes y atribución de la reproducción exacta están visibles', (tester) async {
    await load(tester);
    expect(find.textContaining('Fooh2017'), findsOneWidget);
    expect(find.text('Ficha de la Alte Pinakothek'), findsOneWidget);
    expect(find.text('Archivo exacto de Wikimedia Commons'), findsOneWidget);
    expect(find.text('Declaración CC0 1.0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('título completo y tarjetas con jerarquía en móvil', (tester) async {
    await load(tester, size: const Size(320, 640));
    final title = find.byKey(const ValueKey('worked-example-full-title'));
    expect(tester.widget<Text>(title).data, 'Autorretrato a los 28 años');
    expect(tester.widget<Text>(title).maxLines, isNull);
    expect(find.byKey(const ValueKey('worked-question')), findsOneWidget);
    expect(find.byKey(const ValueKey('worked-student-answer')), findsOneWidget);
    expect(find.byKey(const ValueKey('worked-model-answer')), findsNothing);
    final toggle = find.byKey(const ValueKey('worked-example-model-toggle'));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pump();
    expect(find.byKey(const ValueKey('worked-model-answer')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('verificación histórica distingue tres controles y fuentes', (tester) async {
    await load(tester);
    final chip = find.text('4. Verificación');
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pump();
    expect(find.text('1. Historia del estilo'), findsOneWidget);
    expect(find.text('2. Historia de los tipos'), findsOneWidget);
    expect(find.text('3. Historia de los símbolos culturales'), findsOneWidget);
    expect(find.text('Smarthistory · Durero, 1500'), findsOneWidget);
    expect(find.text('Principios correctivos de Panofsky'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

}
