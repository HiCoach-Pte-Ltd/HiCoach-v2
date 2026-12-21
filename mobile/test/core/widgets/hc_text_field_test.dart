import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/core/widgets/hc_text_field.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pump(WidgetTester t, {String? errorText}) => t.pumpWidget(
    MaterialApp(
      theme: buildHiCoachTheme(),
      home: Scaffold(
        body: HcTextField(
          label: 'WhatsApp number',
          controller: TextEditingController(text: '9123 4567'),
          errorText: errorText,
        ),
      ),
    ),
  );

  testWidgets('a screen reader hears the label as the box\'s name, once', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    await pump(t);

    expect(
      t.getSemantics(find.byType(EditableText)),
      isSemantics(
        isTextField: true,
        label: 'WhatsApp number',
        value: '9123 4567',
      ),
    );
    expect(find.bySemanticsLabel('WhatsApp number'), findsOneWidget);
    expect(find.text('WhatsApp number'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the error under the box is still read', (t) async {
    final handle = t.ensureSemantics();
    await pump(t, errorText: 'Type 8 digits.');

    expect(find.bySemanticsLabel(RegExp('Type 8 digits.')), findsOneWidget);
    handle.dispose();
  });
}
