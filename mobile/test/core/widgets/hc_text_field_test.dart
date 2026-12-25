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

  Iterable<String> said(WidgetTester t) =>
      t.takeAnnouncements().map((a) => a.message);

  testWidgets('an error that appears is announced, once', (t) async {
    await pump(t);
    expect(said(t), isEmpty);
    await pump(t, errorText: 'Type 8 digits.');
    expect(said(t), ['Type 8 digits.']);
    // Built again with the same error.
    await pump(t, errorText: 'Type 8 digits.');
    await t.pump(const Duration(seconds: 2));
    expect(said(t), isEmpty);
    await pump(t, errorText: 'Type a Singapore number.');
    expect(said(t), ['Type a Singapore number.']);
  });

  group('Enter in a box that is off while it is sent', () {
    final sending = ValueNotifier(false);

    Future<bool> hasFocusAfterEnter(
      WidgetTester t,
      FocusHighlightStrategy by,
    ) async {
      FocusManager.instance.highlightStrategy = by;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      final password = TextEditingController(text: 'wrong');
      await t.pumpWidget(
        MaterialApp(
          theme: buildHiCoachTheme(),
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: sending,
              builder: (_, off, _) => HcTextField(
                label: 'Password',
                controller: password,
                enabled: !off,
                onSubmitted: (_) => sending.value = true,
              ),
            ),
          ),
        ),
      );
      bool inBox() =>
          t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus;
      await t.tap(find.byType(TextField));
      await t.pump();
      expect(inBox(), isTrue);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      expect(inBox(), isFalse, reason: 'while it is sent');
      sending.value = false; // refused
      await t.pump();
      await t.pump();
      return inBox();
    }

    testWidgets('on a keyboard the box has the focus again', (t) async {
      expect(
        await hasFocusAfterEnter(t, FocusHighlightStrategy.alwaysTraditional),
        isTrue,
      );
    });

    testWidgets('on a phone it does not open the keyboard again', (t) async {
      expect(
        await hasFocusAfterEnter(t, FocusHighlightStrategy.alwaysTouch),
        isFalse,
      );
    });
  });

  testWidgets('on an iPhone it waits for the button to be read, and an error '
      'put right meanwhile is not said', (t) async {
    await pump(t, errorText: 'Type 8 digits.');
    expect(said(t), isEmpty);
    await t.pump(const Duration(seconds: 1));
    expect(said(t), ['Type 8 digits.']);

    await pump(t, errorText: 'Type a Singapore number.');
    await pump(t);
    await t.pump(const Duration(seconds: 2));
    expect(said(t), isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('where announcing is not supported, as on Android, the error is '
      'a live region instead: read once there too', (t) async {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(supportsAnnounce: false);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final handle = t.ensureSemantics();
    await pump(t, errorText: 'Type 8 digits.');
    await t.pumpAndSettle();
    expect(said(t), isEmpty);
    expect(
      t.getSemantics(find.text('Type 8 digits.')),
      isSemantics(label: 'Type 8 digits.', isLiveRegion: true),
    );
    handle.dispose();
  });

  testWidgets('the error under the box is still read', (t) async {
    final handle = t.ensureSemantics();
    await pump(t, errorText: 'Type 8 digits.');

    expect(find.bySemanticsLabel(RegExp('Type 8 digits.')), findsOneWidget);
    handle.dispose();
  });
}
