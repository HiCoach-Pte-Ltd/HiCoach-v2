import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/layout/wide_layout.dart';
import 'package:hi_coach/core/widgets/empty_state_card.dart';
import 'package:hi_coach/core/widgets/ink_band.dart';
import 'package:hi_coach/core/widgets/page_list.dart';
import 'package:hi_coach/core/widgets/side_menu.dart';

import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:material_ui/material_ui.dart';

import 'package:material_symbols_icons/symbols.dart';

import '../../support/fake_api.dart';
import '../../support/slow_answer.dart' show slow;
import '../../support/parse_example.dart' show readExample;
import '../../support/word_split.dart' show brokenWords;
import '../home/home_screen_test.dart' show deepCopy, saturdayMorning;

const _overview = '/api/v1/coach/students/overview';
const _chats = '/api/v1/coach/conversations';

void testPhone(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await body(t);
  });
}

Object? homeJson() => readExample('coach_home');

Map<String, dynamic> overviewJson() =>
    deepCopy(readExample('coach_students_overview')) as Map<String, dynamic>;

/// The coach's app on the Students tab, the list answered with [json].
Future<TestApp> openStudents(
  WidgetTester t, {
  Map<String, dynamic>? json,
  Map<String, dynamic> Function()? live,
}) async {
  final body = json ?? overviewJson();
  final app = TestApp(
    token: 'tok',
    now: saturdayMorning,
    reply: (o) => switch ((o.method, o.path)) {
      (_, '/api/v1/me') => jsonReply(200, {'user': userJson()}),
      ('GET', '/api/v1/coach/home') => jsonReply(200, homeJson()),
      ('GET', _overview) => jsonReply(200, live?.call() ?? body),
      ('POST', _chats) => jsonReply(201, {
        'conversation': {'id': 'chat-lisa'},
      }),
      _ => errorReply(404, 'not_found'),
    },
  );
  await app.pump(t);
  app.container.read(routerProvider).go(Routes.students);
  await t.pumpAndSettle();
  return app;
}

String path(TestApp app) =>
    app.container.read(routerProvider).state.uri.toString();

Finder button(String semanticsLabel) => find.bySemanticsLabel(semanticsLabel);

Future<void> tapButton(WidgetTester t, String label) async {
  await t.ensureVisible(button(label));
  await t.pumpAndSettle();
  await t.tap(button(label));
  await t.pumpAndSettle();
}

/// The app's own fonts, so widths are the real ones (tests otherwise draw
/// every letter as the same square).
Future<void> loadAppFonts() async {
  for (final (family, files) in [
    ('Sora', ['Sora-SemiBold', 'Sora-Bold']),
    (
      'PlusJakartaSans',
      [
        'PlusJakartaSans-Regular',
        'PlusJakartaSans-Medium',
        'PlusJakartaSans-SemiBold',
      ],
    ),
  ]) {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(
        Future.value(
          ByteData.sublistView(File('assets/fonts/$f.ttf').readAsBytesSync()),
        ),
      );
    }
    await loader.load();
  }
}

void main() {
  testPhone('shows each student with their figures', (t) async {
    await openStudents(t);
    expect(find.text('Students'), findsWidgets);
    expect(find.text('3 students'), findsOneWidget);
    expect(find.text('Chloe'), findsOneWidget);
    expect(find.text('9 this year · Lisa Moh pays'), findsOneWidget);
    expect(find.text('14'), findsOneWidget);
    expect(find.text(r'S$1,120'), findsOneWidget);
    expect(find.text('Tue 8 Dec'), findsOneWidget);
    expect(
      find.text('Lisa has 3 h of tennis credit left, expires 30 Nov 2027'),
      findsOneWidget,
    );
    // Chloe's package has a bar; James's credit, not from a package, has none.
    expect(find.byKey(const ValueKey('package-bar')), findsOneWidget);
    expect(
      find.text(
        'James has 2 h 30 min of tennis credit left, 1 h expires 31 Dec',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('@'), findsNothing);
  });

  testPhone('the title and the count are on the dark top, which stays', (
    t,
  ) async {
    await openStudents(t);
    final band = find.ancestor(
      of: find.text('3 students'),
      matching: find.byType(HcInkBand),
    );
    expect(band, findsOneWidget);
    expect(
      find.descendant(of: band, matching: find.text('Students')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byType(HcPageList), matching: band),
      findsNothing,
    );
  });

  testWidgets('on a computer the list is one column in the middle', (t) async {
    t.view.physicalSize = const Size(1280, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await openStudents(t);
    expect(find.byType(HcInkBand), findsNothing);
    final column = t.getRect(find.byType(HcPageList));
    expect(column.width, wideReadingWidth);
    expect(column.center.dx, (HcSideMenu.width + 1280) / 2);
  });

  testPhone('a student with nothing taught shows the next lesson', (t) async {
    await openStudents(t);
    expect(find.text('Alex Tan'), findsOneWidget);
    expect(
      find.text('No lessons yet · Next lesson Sat 19 Dec, 9:00 am'),
      findsOneWidget,
    );
    expect(find.text('lessons'), findsNWidgets(2));
  });

  // Issue 263: a lesson was booked and the card showed no next lesson.
  testPhone('a student with lessons taught shows the next lesson too', (
    t,
  ) async {
    await openStudents(t);
    expect(find.text('Next lesson Sat 12 Dec, 11:00 am'), findsOneWidget);
  });

  testPhone('search keeps the matching students', (t) async {
    await openStudents(t);
    await t.enterText(find.byType(TextField), 'lisa');
    await t.pumpAndSettle();
    expect(find.text('Chloe'), findsOneWidget);
    expect(find.text('James Wong'), findsNothing);
    await t.enterText(find.byType(TextField), 'zzz');
    await t.pumpAndSettle();
    expect(find.text('No student or parent with that name.'), findsOneWidget);
  });

  testPhone('a search leaves out the row of those invited, and stays when the '
      'list is pulled down', (t) async {
    final json = overviewJson()..['invited_line'] = 'Mr Ong';
    final app = await openStudents(t, live: () => json);
    expect(find.text('Invited, not joined yet'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'lisa');
    await t.pumpAndSettle();
    expect(find.text('Invited, not joined yet'), findsNothing);
    final reads = app.requestsTo('GET', _overview).length;
    json['count_line'] = '9 students';
    await t.fling(find.text('Chloe'), const Offset(0, 400), 1000);
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', _overview), hasLength(reads + 1));
    expect(find.text('9 students'), findsOneWidget);
    expect(find.text('lisa'), findsOneWidget);
    expect(find.text('Chloe'), findsOneWidget);
    expect(find.text('James Wong'), findsNothing);
  });

  testPhone('Message opens the chat with whoever pays', (t) async {
    final app = await openStudents(t);
    await tapButton(t, 'Message Lisa');
    final sent = app.requestsTo('POST', _chats).single.data as Map;
    expect(sent, {'person_id': '0f1e2d3c-4b5a-4968-8776-655443322102'});
    expect(path(app), Routes.chat('chat-lisa'));
  });

  testPhone('Message pressed twice opens one chat', (t) async {
    final app = await openStudents(t);
    final answer = slow(app);
    await t.tap(button('Message Lisa'));
    await t.pump();
    await t.tap(button('Message Lisa'));
    await t.pump();
    answer();
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', _chats), hasLength(1));
  });

  testPhone('credit for each sport is shown', (t) async {
    final json = overviewJson();
    (((json['students'] as List)[1] as Map)['credit'] as List).add({
      'line': 'Lisa has 1 h of padel credit left, expires 31 Dec',
      'package_used': null,
    });
    await openStudents(t, json: json);
    expect(find.textContaining('3 h of tennis credit'), findsOneWidget);
    expect(find.textContaining('1 h of padel credit'), findsOneWidget);
  });

  testPhone(
    'a student who has left keeps only Message, and the card says why',
    (t) async {
      final json = overviewJson();
      ((json['students'] as List)[1] as Map)['shut_line'] =
          'Lisa is no longer on HiCoach.';
      await openStudents(t, json: json);
      expect(find.text('Lisa is no longer on HiCoach.'), findsOneWidget);
      expect(button('Message Lisa'), findsOneWidget);
      expect(button('New lesson for Chloe'), findsNothing);
      expect(button('Send Lisa a package'), findsNothing);
      expect(button('New lesson for James Wong'), findsOneWidget);
    },
  );

  testPhone('New lesson and Package open with the student chosen', (t) async {
    final app = await openStudents(t);
    const learner = '5b0c9d0e-6f1a-4b2c-8d3e-4f5a6b7c8d02';
    const payer = '0f1e2d3c-4b5a-4968-8776-655443322102';
    await tapButton(t, 'New lesson for Chloe');
    expect(path(app), Routes.lessonLinkFor(learner, payer));
    app.container.read(routerProvider).go(Routes.students);
    await t.pumpAndSettle();
    await tapButton(t, 'Send Lisa a package');
    expect(path(app), Routes.packageSendTo(learner, payer));
  });

  testPhone('Package with no package on offer opens Packages', (t) async {
    final json = overviewJson()..['packages_on_offer'] = false;
    final app = await openStudents(t, json: json);
    await tapButton(t, 'Send Lisa a package');
    expect(path(app), Routes.settingsPackages);
  });

  testPhone(
    'the three buttons are equal and say the whole action to screen readers',
    (t) async {
      await openStudents(t);
      final sizes = [
        for (final label in [
          'Message Lisa',
          'New lesson for Chloe',
          'Send Lisa a package',
        ])
          t.getSize(button(label)),
      ];
      expect(sizes.toSet(), hasLength(1));
      expect(find.text('Message'), findsWidgets);
      expect(find.text('Package'), findsWidgets);
    },
  );

  testPhone('no students yet', (t) async {
    final app = await openStudents(
      t,
      json: {
        'count_line': '0 students',
        'packages_on_offer': false,
        'students': <Object>[],
      },
    );
    expect(
      find.widgetWithText(
        HcEmptyStateCard,
        'They show here once they book or accept a lesson.',
      ),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNothing);
    await t.tap(find.text('Invite students'));
    await t.pumpAndSettle();
    expect(path(app), startsWith(Routes.invite));
  });

  testPhone('those invited who have not joined are named, and open Invite', (
    t,
  ) async {
    const names = 'Mr Ong, Aaron Lee, Mrs Goh and 2 more';
    final app = await openStudents(
      t,
      json: {
        'count_line': '0 students',
        'invited_line': names,
        'packages_on_offer': false,
        'students': <Object>[],
      },
    );
    expect(find.text('Invited, not joined yet'), findsOneWidget);
    await t.tap(find.text(names));
    await t.pumpAndSettle();
    expect(path(app), startsWith(Routes.invite));
  });

  testPhone('a list that does not load can be tried again', (t) async {
    var fail = true;
    final app = TestApp(
      token: 'tok',
      now: saturdayMorning,
      reply: (o) {
        if (o.path == '/api/v1/me') return jsonReply(200, {'user': userJson()});
        if (o.path == '/api/v1/coach/home') return jsonReply(200, homeJson());
        if (o.path != _overview) return errorReply(404, 'not_found');
        return fail
            ? errorReply(500, 'server_error')
            : jsonReply(200, overviewJson());
      },
    );
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.students);
    await t.pumpAndSettle();
    expect(find.text("Couldn't load your students."), findsOneWidget);
    fail = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('Chloe'), findsOneWidget);
  });

  testPhone('screen readers can press the three buttons', (t) async {
    final handle = t.ensureSemantics();
    await openStudents(t);
    for (final label in [
      'Message Lisa',
      'New lesson for Chloe',
      'Send Lisa a package',
    ]) {
      expect(
        t.getSemantics(button(label)),
        isSemantics(isButton: true, hasTapAction: true),
        reason: label,
      );
    }
    handle.dispose();
  });

  // Brand "Icons": outlined, never filled; a package is a ticket, as in Settings.
  testPhone('the card icons are outlined and Package shows a ticket', (
    t,
  ) async {
    await openStudents(t);
    final icons = t.widgetList<Icon>(find.byType(Icon)).toList();
    expect(icons, isNotEmpty);
    for (final icon in icons) {
      expect(icon.fill ?? 0, 0, reason: '${icon.icon} is filled');
    }
    final packageButton = find.bySemanticsLabel('Send Lisa a package');
    expect(
      find.descendant(
        of: packageButton,
        matching: find.byIcon(Symbols.confirmation_number_rounded),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Symbols.send_rounded), findsNothing);
  });

  testWidgets('with large text on a small phone the button words fit', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.runAsync(loadAppFonts);
    await openStudents(t);
    // Large text from here: Home, where the app starts, isn't under test.
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    await t.pumpAndSettle();
    for (final word in ['Message', 'New lesson', 'Package']) {
      final paragraph = t.renderObject<RenderParagraph>(find.text(word).first);
      expect(paragraph.didExceedMaxLines, isFalse, reason: word);
    }
    final sizes = {
      for (final label in [
        'Message Lisa',
        'New lesson for Chloe',
        'Send Lisa a package',
      ])
        t.getSize(button(label)),
    };
    expect(sizes, hasLength(1));
  });

  testWidgets('a long name stays whole with very large text on a small phone', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.runAsync(loadAppFonts);
    const name = 'Muhammad Venkataraghavan';
    await openStudents(
      t,
      live: () {
        final json = overviewJson();
        (json['students'] as List).first['name'] = name;
        return json;
      },
    );
    t.platformDispatcher.textScaleFactorTestValue = 2;
    await t.pumpAndSettle();
    expect(find.text(name), findsOneWidget);
    expect(brokenWords(t).where((w) => w.contains(name)), isEmpty);
  });

  testPhone('after adding a package, Package sends one', (t) async {
    var onOffer = false;
    final app = await openStudents(
      t,
      live: () => overviewJson()..['packages_on_offer'] = onOffer,
    );
    await tapButton(t, 'Send Lisa a package');
    expect(path(app), Routes.settingsPackages);
    onOffer = true;
    app.container.read(routerProvider).pop();
    await t.pumpAndSettle();
    await tapButton(t, 'Send Lisa a package');
    expect(path(app), startsWith(Routes.packageSend));
  });
}
