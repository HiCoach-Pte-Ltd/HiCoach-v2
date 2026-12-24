import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/core/layout/wide_layout.dart';
import 'package:hi_coach/core/widgets/ink_band.dart';
import 'package:hi_coach/core/widgets/page_band.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';

const _c = HiCoachColors.brand;

Future<void> _pump(
  WidgetTester t, {
  bool wide = false,
  Widget? fill,
  Widget? footer,
}) async {
  t.view.physicalSize = const Size(390, 800);
  t.view.devicePixelRatio = 1;
  t.view.padding = const FakeViewPadding(top: 40);
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: buildHiCoachTheme(),
      home: HcLayout(
        wide: wide,
        child: HcInnerPage(
          band: HcPageBand(
            onBack: () {},
            title: 'Your holidays',
            about: 'Two are set.',
            trailing: HcBandButton('Done', onPressed: () {}),
          ),
          fill: fill,
          footer: footer,
          children: const [SizedBox(height: 2000, child: Text('Rows'))],
        ),
      ),
    ),
  );
}

Color? _colour(WidgetTester t, String text) =>
    t.widget<Text>(find.text(text)).style?.color;

void main() {
  group('how far the browser goes back once a page is done with', () {
    int steps(List<String> pages, {bool Function(String)? over}) => stepsToSame(
      [for (final p in pages) Uri.parse(p)],
      pages.length - 1,
      over: over,
    );
    bool holiday(String path) => path.startsWith('/holiday');

    test('one, when the entry before is the same page', () {
      expect(steps(['/settings', '/bank', '/bank']), 1);
    });

    test('none, when it is another page, or the same one of another tab', () {
      expect(steps(['/bank', '/settings', '/bank']), 0);
      expect(steps(['/lessons?tab=1', '/lessons']), 0);
      expect(steps(['/bank']), 0);
    });

    test('past the pages that are over too, and no others', () {
      expect(
        steps([
          '/schedule',
          '/holiday/who',
          '/holiday',
          '/schedule',
        ], over: holiday),
        3,
      );
      expect(
        steps(['/schedule', '/wallet', '/holiday', '/schedule'], over: holiday),
        0,
      );
    });
  });

  testWidgets('on a phone: a dark band with Back, the title and its line, on '
      'the grey page', (t) async {
    final h = t.ensureSemantics();
    await _pump(t);
    expect(find.byType(HcInkBand), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(_colour(t, 'Your holidays'), _c.paper);
    expect(_colour(t, 'Two are set.'), _c.greyOnDark);
    expect(
      t.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      _c.paper2,
    );
    expect(
      t.getSemantics(find.text('Your holidays')),
      isSemantics(isHeader: true),
    );
    await expectLater(t, meetsGuideline(textContrastGuideline));
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    h.dispose();
  });

  testWidgets('the band scrolls away and the clock stays light on dark', (
    t,
  ) async {
    await _pump(t);
    await t.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await t.pumpAndSettle();
    expect(find.text('Your holidays').hitTestable(), findsNothing);
    final clock = t.binding.renderViews.first.debugLayer!
        .find<SystemUiOverlayStyle>(const Offset(195, 5));
    expect(clock, lightStatusBar);
    expect(t.getTopLeft(find.byType(CustomScrollView)).dy, 40);
  });

  testWidgets('beside the dark menu the same top is drawn on the page', (
    t,
  ) async {
    await _pump(t, wide: true);
    expect(find.byType(HcInkBand), findsNothing);
    expect(_colour(t, 'Your holidays'), _c.ink);
    expect(_colour(t, 'Two are set.'), _c.grey);
  });

  testWidgets('what fills the page takes the place of its rows, and the '
      'button stays at the bottom', (t) async {
    await _pump(
      t,
      fill: const Text('Loading'),
      footer: FilledButton(onPressed: () {}, child: const Text('Continue')),
    );
    expect(find.text('Rows'), findsNothing);
    expect(
      t.getTopLeft(find.text('Loading')).dy,
      t.getBottomLeft(find.byType(HcInkBand)).dy + HiCoachShape.space40,
    );
    final button = t.getRect(find.byType(FilledButton));
    expect(button.bottom, 800 - HiCoachShape.space16);
    expect(button.width, 390 - 2 * HiCoachShape.space20);
  });

  testWidgets("what couldn't load stands at the same height on every tab", (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = TestApp(
      token: 'tok',
      reply: (o) => o.path == '/api/v1/me'
          ? jsonReply(200, {'user': userJson()})
          : errorReply(500, 'internal'),
    );
    await app.pump(t);
    for (final (route, words) in [
      (Routes.home, "Couldn't load your day."),
      (Routes.schedule, "Couldn't load your schedule."),
      (Routes.scheduleRequests, "Couldn't load your requests."),
      (Routes.students, "Couldn't load your students."),
      (Routes.messages, "Couldn't load your messages."),
      (Routes.wallet, "Couldn't load your wallet."),
      (Routes.notices, "Couldn't load your notifications."),
      (Routes.lesson('l1'), "Couldn't load this lesson."),
      (Routes.chat('c1'), "Couldn't load this chat."),
    ]) {
      app.container.read(routerProvider).go(route);
      await t.pumpAndSettle();
      final top = t.getBottomLeft(find.byType(HcInkBand).last).dy;
      expect(
        t.getTopLeft(find.text(words)).dy - top,
        HiCoachShape.space40 + HiCoachShape.margin,
        reason: route,
      );
    }
  });

  // Nothing here loads, so each page shows no more than its top: the way back
  // is there even then.
  testWidgets("every page opened from the coach's tabs has it", (t) async {
    final app = TestApp(
      token: 'tok',
      reply: (o) => o.path == '/api/v1/me'
          ? jsonReply(200, {'user': userJson()})
          : errorReply(404, 'not_found'),
    );
    await app.pump(t);
    for (final route in [
      Routes.lesson('l1'),
      Routes.reschedule('l1'),
      Routes.groupClass('g1'),
      Routes.lessonLink,
      Routes.inviteFrom(0),
      Routes.student('s1'),
      Routes.newChat,
      Routes.notices,
      Routes.holiday,
      Routes.holidays,
      Routes.holidayWho,
      Routes.studentsAway,
      Routes.settings,
      Routes.settingsPackages,
    ]) {
      app.container.read(routerProvider).go(route);
      await t.pumpAndSettle();
      expect(find.byType(HcPageBand), findsOneWidget, reason: route);
      expect(
        t.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        _c.paper2,
        reason: route,
      );
    }
  });
}
