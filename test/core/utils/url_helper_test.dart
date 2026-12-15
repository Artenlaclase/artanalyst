import 'package:art_analyst_app/core/utils/url_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('UX-08.1: en VM conserva el enlace oficial y permite copiarlo',
      (tester) async {
    const url = 'https://example.org/museum/artwork';
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) {
          return TextButton(
            onPressed: () => openExternalUrl(context, url, title: 'Fuente oficial'),
            child: const Text('Consultar'),
          );
        }),
      ),
    ));
    await tester.tap(find.text('Consultar'));
    await tester.pumpAndSettle();
    expect(copied, url);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Fuente oficial'), findsOneWidget);
    expect(tester.widget<SelectableText>(find.byType(SelectableText)).data, url);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Entendido'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });
}
