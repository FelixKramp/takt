// Feature 22, A8: Jede Zahl auf dem Schirm steht in einem StripeDodge.
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/takt/stripe/stripe.dart';

Future<void> expectDigitsDodge(WidgetTester t) async {
  expect(t.takeException(), isNull);
  final digits = t.allRenderObjects.whereType<RenderParagraph>().where((p) =>
      RegExp(r'\d').hasMatch(p.text.toPlainText(includeSemanticsLabels: false)));
  for (final p in digits) {
    RenderObject? o = p.parent;
    while (o != null && o is! RenderStripeDodge) {
      o = o.parent;
    }
    expect(o, isNotNull,
        reason: '"${p.text.toPlainText()}" steht ohne StripeDodge');
  }
}
