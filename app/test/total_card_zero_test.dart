import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:squared/src/screens/home_screen.dart';
import 'package:squared/src/theme.dart';
import 'package:squared_core/squared_core.dart';

/// Set SCREENSHOTS=dir to save PNGs of the cards in light and dark.
final _shots = Platform.environment['SCREENSHOTS'];

Future<void> _readFonts() async {
  final root =
      '${Platform.environment['FLUTTER_ROOT']}'
      '/bin/cache/artifacts/material_fonts';
  final roboto = FontLoader('Roboto');
  for (final w in ['Regular', 'Medium', 'Bold', 'Black']) {
    roboto.addFont(
      File('$root/Roboto-$w.ttf').readAsBytes().then(ByteData.sublistView),
    );
  }
  await roboto.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(
      File('$root/MaterialIcons-Regular.otf')
          .readAsBytes()
          .then(ByteData.sublistView),
    );
  await icons.load();
}

Future<void> _pump(WidgetTester tester, Brightness b, Money owe) async {
  tester.view.physicalSize = const Size(1170, 450);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(b),
      home: Scaffold(
        // A list, like Home, so the cards take their natural height.
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TotalCard(
                    label: 'You are owed',
                    amount: Money(15450, 'GBP'),
                    owed: true,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TotalCard(label: 'You owe', amount: owe, owed: false),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _shot(WidgetTester tester, String name) async {
  if (_shots == null) return;
  await tester.runAsync(() async {
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final image = await layer.toImage(Offset.zero & tester.view.physicalSize);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$_shots/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}

void main() {
  for (final b in Brightness.values) {
    testWidgets('a zero balance card is neutral with no arrow (${b.name})', (
      tester,
    ) async {
      if (_shots != null) await tester.runAsync(_readFonts);
      await _pump(tester, b, Money(0, 'GBP'));
      final palette = b == Brightness.dark
          ? SquaredPalette.dark
          : SquaredPalette.light;

      final zero = tester.widget<Container>(
        find.byKey(const Key('total-card-zero')),
      );
      final box = zero.decoration! as BoxDecoration;
      expect(box.color, palette.card);
      expect(find.byIcon(Icons.arrow_downward_rounded), findsNothing);
      // The owed card keeps its colour and arrow.
      expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
      // Dropping the arrow does not change the card's height.
      final zeroHeight = tester
          .getSize(find.byKey(const Key('total-card-zero')))
          .height;
      // £1.00 is as wide as £0.00, so only the arrow differs.
      await _pump(tester, b, Money(-100, 'GBP'));
      await tester.pump();
      expect(
        tester.getSize(find.byKey(const Key('total-card')).last).height,
        zeroHeight,
      );
      await _pump(tester, b, Money(0, 'GBP'));
      await tester.pump();
      await _shot(tester, 'zero-${b.name}');
    });
  }

  testWidgets('a non-zero owe card keeps rose and its arrow', (tester) async {
    await _pump(tester, Brightness.light, Money(-2200, 'GBP'));
    expect(find.byKey(const Key('total-card-zero')), findsNothing);
    expect(find.byIcon(Icons.arrow_downward_rounded), findsOneWidget);
  });
}
