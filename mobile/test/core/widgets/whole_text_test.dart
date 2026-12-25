import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/whole_text.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  /// How large [text] is drawn, 16 by its style, in 200 pixels at twice the
  /// usual text size.
  Future<double> drawn(WidgetTester t, String text) async {
    await t.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Center(
            child: SizedBox(
              width: 200,
              child: HcWholeWords(text, style: const TextStyle(fontSize: 16)),
            ),
          ),
        ),
      ),
    );
    expect(t.takeException(), isNull);
    return t.widget<Text>(find.text(text)).textScaler!.scale(16);
  }

  testWidgets('a word a little too wide is drawn smaller, and stays whole', (
    t,
  ) async {
    expect(await drawn(t, 'See you then'), 32);
    final size = await drawn(t, 'Congratulations');
    expect(size, lessThan(32));
    expect(t.getSize(find.byType(Text)).width, lessThanOrEqualTo(200));
  });

  testWidgets('more letters in a row than any word has go on to the next '
      'line, and nothing is shrunk for it', (t) async {
    final laugh = 'ha' * 100;
    expect(await drawn(t, laugh), 32);
    expect(await drawn(t, 'See you then $laugh'), 32);
    expect(t.getSize(find.byType(Text)).height, greaterThan(100));
  });

  testWidgets('a sentence in Chinese, which has no spaces, keeps its size; a '
      'name stays whole', (t) async {
    expect(await drawn(t, '好的，谢谢教练！星期六见。'), 32);
    expect(t.getSize(find.byType(Text)).height, greaterThan(60));
    expect(await drawn(t, 'See you then 好的，谢谢教练！星期六见。'), 32);
    expect(await drawn(t, '司马相如林美玲'), lessThan(32));
  });
}
