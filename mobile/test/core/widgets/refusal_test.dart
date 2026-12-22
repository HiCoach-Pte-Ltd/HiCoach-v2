import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/core/widgets/refusal.dart';
import 'package:material_ui/material_ui.dart';

/// A page 2,000 px tall with the refusal at its top or its bottom.
Widget _page({
  required ScrollController scroll,
  String? message,
  bool atTop = true,
  bool still = false,
}) {
  final refusal = [if (message != null) HcRefusal(message)];
  return MaterialApp(
    theme: buildHiCoachTheme(),
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: still),
      child: Scaffold(
        body: SingleChildScrollView(
          controller: scroll,
          child: Column(
            children: [
              if (atTop) ...refusal,
              const SizedBox(height: 2000),
              if (!atTop) ...refusal,
            ],
          ),
        ),
      ),
    ),
  );
}

void main() {
  const full = 'The class is full.';

  for (final atTop in [true, false]) {
    testWidgets('comes into view from ${atTop ? 'above' : 'below'}', (t) async {
      final scroll = ScrollController(initialScrollOffset: atTop ? 1200 : 0);
      addTearDown(scroll.dispose);
      await t.pumpWidget(_page(scroll: scroll, atTop: atTop));
      await t.pumpWidget(_page(scroll: scroll, atTop: atTop, message: full));
      await t.pumpAndSettle();
      expect(find.text(full).hitTestable(), findsOneWidget);
    });
  }

  testWidgets('leaves the page where it is when it is in view', (t) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await t.pumpWidget(_page(scroll: scroll));
    await t.pumpWidget(_page(scroll: scroll, message: full));
    await t.pumpAndSettle();
    expect(scroll.offset, 0);
  });

  testWidgets('another refusal is shown too, at once with reduced motion', (
    t,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await t.pumpWidget(_page(scroll: scroll, message: full, still: true));
    scroll.jumpTo(1200);
    await t.pumpWidget(
      _page(scroll: scroll, message: 'It has started.', still: true),
    );
    await t.pump();
    expect(find.text('It has started.').hitTestable(), findsOneWidget);
  });

  testWidgets('is read out as it appears', (t) async {
    final semantics = t.ensureSemantics();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await t.pumpWidget(_page(scroll: scroll, message: full));
    expect(
      t.getSemantics(find.text(full)),
      isSemantics(label: full, isLiveRegion: true),
    );
    semantics.dispose();
  });
}
