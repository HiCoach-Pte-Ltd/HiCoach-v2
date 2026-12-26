import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/api/api_error.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/widgets/class_card.dart';
import 'package:hi_coach/core/widgets/empty_state_card.dart';
import 'package:hi_coach/core/widgets/lesson_card.dart';
import 'package:hi_coach/features/rain/rain.dart';
import 'package:material_ui/material_ui.dart';

import 'package:hi_coach/core/widgets/typed_text.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart' show readExample;
import '../home/home_screen_test.dart' show deepCopy, saturdayMorning;
import 'students_screen_test.dart'
    show homeJson, loadAppFonts, overviewJson, path, testPhone;

const _chloe = '5b0c9d0e-6f1a-4b2c-8d3e-4f5a6b7c8d02';
const chloePage = '/api/v1/coach/students/$_chloe';

Map<String, dynamic> pageJson() =>
    deepCopy(readExample('coach_student')) as Map<String, dynamic>;

/// The coach's app on Chloe's page, opened from her card on Students.
Future<TestApp> openChloe(
  WidgetTester t, {
  Map<String, dynamic>? json,
  bool failSave = false,
  FutureOr<ResponseBody> Function(RequestOptions)? save,
  FutureOr<ResponseBody> Function(RequestOptions)? more,
}) async {
  final body = json ?? pageJson();
  final app = TestApp(
    token: 'tok',
    now: saturdayMorning,
    reply: (o) {
      return switch ((o.method, o.path)) {
        (_, '/api/v1/me') => jsonReply(200, {'user': userJson()}),
        ('GET', '/api/v1/coach/home') => jsonReply(200, homeJson()),
        ('GET', '/api/v1/coach/students/overview') => jsonReply(
          200,
          overviewJson(),
        ),
        ('GET', chloePage) => jsonReply(200, body),
        ('PUT', '$chloePage/note') when save != null => save(o),
        ('GET', '$chloePage/history') when more != null => more(o),
        ('GET', '$chloePage/history') => jsonReply(200, {
          'lessons': [
            {
              'id': 'old-lesson',
              'starts_at': '2026-11-14T09:00:00+08:00',
              'ends_at': '2026-11-14T10:00:00+08:00',
              'location_name': 'Bishan court 2',
              'class_title': null,
              'outcome': 'Cancelled by you',
            },
          ],
          'next_page': null,
        }),
        ('PUT', '$chloePage/note') when failSave => errorReply(
          422,
          'note_too_long',
        ),
        ('PUT', '$chloePage/note') => jsonReply(200, {
          'note': {'text': 'Serve is better', 'saved_on': 'Sat 12 Dec'},
        }),
        _ => errorReply(404, 'not_found'),
      };
    },
  );
  await app.pump(t);
  app.container.read(routerProvider).go(Routes.students);
  await t.pumpAndSettle();
  await t.tap(find.text('Chloe'));
  await t.pumpAndSettle();
  return app;
}

Finder get _save => find.widgetWithText(FilledButton, 'Save');

void main() {
  testPhone('tapping a student opens their page, Back returns', (t) async {
    final app = await openChloe(t);
    expect(path(app), '/students/$_chloe');
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(path(app), '/students');
  });

  testPhone("a student who isn't this coach's leads to Students", (t) async {
    final app = await openChloe(t);
    app.container.read(routerProvider).go(Routes.student('someone-else'));
    await t.pumpAndSettle();
    expect(find.text('test message for not_found'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    await t.tap(find.text('Go to your students'));
    await t.pumpAndSettle();
    expect(path(app), Routes.students);
  });

  testPhone('a screen reader can open the page from the card', (t) async {
    final handle = t.ensureSemantics();
    final app = TestApp(
      token: 'tok',
      now: saturdayMorning,
      reply: (o) => switch ((o.method, o.path)) {
        (_, '/api/v1/me') => jsonReply(200, {'user': userJson()}),
        ('GET', '/api/v1/coach/home') => jsonReply(200, homeJson()),
        ('GET', '/api/v1/coach/students/overview') => jsonReply(
          200,
          overviewJson(),
        ),
        ('GET', chloePage) => jsonReply(200, pageJson()),
        _ => errorReply(404, 'not_found'),
      },
    );
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.students);
    await t.pumpAndSettle();
    const label = 'Chloe, 9 this year · Lisa Moh pays';
    expect(
      t.getSemantics(find.bySemanticsLabel(label)),
      isSemantics(isButton: true, hasTapAction: true),
    );
    t.semantics.tap(find.semantics.byLabel(label));
    await t.pumpAndSettle();
    expect(path(app), '/students/$_chloe');
    handle.dispose();
  });

  testPhone('shows the card, the note, what is coming up and history', (
    t,
  ) async {
    await openChloe(t);
    expect(find.text(r'S$1,120'), findsOneWidget);
    expect(
      find.text('Lisa has 3 h of tennis credit left, expires 30 Nov 2027'),
      findsOneWidget,
    );
    expect(find.text('Your note'), findsOneWidget);
    expect(
      find.text(
        'Backhand is getting stronger. Wants to try the junior league.',
      ),
      findsOneWidget,
    );
    expect(find.text('Saved Sat 5 Dec · only you see this'), findsOneWidget);
    expect(find.text('Coming up'), findsOneWidget);
    expect(find.byType(HcLessonCard), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    for (final outcome in [
      r'S$76.12 earned',
      'Cancelled by Lisa',
      r'S$76.12 late cancel',
      'Cancelled for weather',
    ]) {
      expect(find.text(outcome), findsOneWidget);
    }
    expect(find.text('Tue 8 Dec'), findsWidgets);
    expect(find.text('4:00 to 5:00 pm'), findsOneWidget);
    expect(find.text('Bishan court 2'), findsWidgets);
    expect(find.text('Sat 12 Dec'), findsOneWidget);
    expect(find.text('Show more'), findsNothing);
    expect(find.textContaining('@'), findsNothing);
  });

  testPhone('group classes stand among the lessons, by time and name', (
    t,
  ) async {
    final json = pageJson();
    json['coming_up_classes'] = [
      {
        'id': 'class-to-come',
        'title': "Beginners' clinic",
        'starts_at': '2026-12-12T09:00:00+08:00',
        'ends_at': '2026-12-12T10:00:00+08:00',
        'location_name': 'Kallang Tennis Centre',
        'capacity': 4,
        'joined': 3,
        'joined_line': '3 of 4 joined',
        'weekly': false,
        'ended': null,
        'rain': null,
      },
    ];
    ((json['history'] as Map<String, dynamic>)['lessons'] as List).insert(0, {
      'id': 'class-before',
      'starts_at': '2026-12-09T18:00:00+08:00',
      'ends_at': '2026-12-09T19:00:00+08:00',
      'location_name': 'Kallang Tennis Centre',
      'class_title': 'Rally club',
      'outcome': 'Too few students',
    });
    final app = await openChloe(t, json: json);
    // 9:00 am, before the lesson at 11:00 am.
    expect(
      t.getTopLeft(find.byType(HcClassCard)).dy,
      lessThan(t.getTopLeft(find.byType(HcLessonCard)).dy),
    );
    expect(find.text("Beginners' clinic"), findsOneWidget);
    await t.ensureVisible(find.text('Rally club'));
    expect(find.text('Too few students'), findsOneWidget);
    await t.tap(find.text('Rally club'));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('GET', '/api/v1/coach/group_classes/class-before'),
      isNotEmpty,
    );
  });

  testPhone("a lesson before 8 am stands under Singapore's day", (t) async {
    final json = pageJson();
    ((json['coming_up'] as List).single as Map)
      ..['starts_at'] = '2026-12-16T07:00:00+08:00'
      ..['ends_at'] = '2026-12-16T08:00:00+08:00';
    await openChloe(t, json: json);
    expect(find.text('Wed 16 Dec'), findsOneWidget);
    expect(find.text('Tue 15 Dec'), findsNothing);
  });

  testPhone('rain on a lesson coming up names NEA under the lessons', (
    t,
  ) async {
    final json = pageJson();
    ((json['coming_up'] as List).single as Map)['rain'] = readExample(
      'lesson_rain',
    );
    await openChloe(t, json: json);
    expect(find.text(RainCredit.label), findsOneWidget);
  });

  testPhone('with no rain on a lesson, no weather source is named', (t) async {
    await openChloe(t);
    expect(find.text(RainCredit.label), findsNothing);
  });

  testPhone('Show more adds the next page', (t) async {
    final json = pageJson();
    (json['history'] as Map<String, dynamic>)['next_page'] = 2;
    final app = await openChloe(t, json: json);
    await t.ensureVisible(find.text('Show more'));
    await t.tap(find.text('Show more'));
    await t.pumpAndSettle();
    expect(
      app
          .requestsTo('GET', '$chloePage/history')
          .single
          .queryParameters['page'],
      '2',
    );
    expect(find.text('Cancelled by you'), findsOneWidget);
    expect(find.text('Cancelled for weather'), findsOneWidget);
    expect(find.text('Show more'), findsNothing);
  });

  testPhone('Save is on once the note changes, and saves it', (t) async {
    final app = await openChloe(t);
    expect(t.widget<FilledButton>(_save).onPressed, isNull);
    await t.enterText(find.byType(TextField), 'Serve is better');
    await t.pump();
    expect(t.widget<FilledButton>(_save).onPressed, isNotNull);
    await t.tap(_save);
    await t.pumpAndSettle();
    expect(app.requestsTo('PUT', '$chloePage/note').single.data, {
      'text': 'Serve is better',
      'shown': (pageJson()['note'] as Map)['text'],
    });
    expect(find.text('Saved Sat 12 Dec · only you see this'), findsOneWidget);
    expect(t.widget<FilledButton>(_save).onPressed, isNull);
  });

  testPhone('a note changed since on another phone is shown under what was '
      'typed, and only then replaced', (t) async {
    const now = {'text': 'Volleys next.', 'saved_on': 'Sat 12 Dec'};
    final app = await openChloe(
      t,
      save: (o) => (o.data as Map)['shown'] == now['text']
          ? jsonReply(200, {
              'note': {'text': 'Serve is better', 'saved_on': 'Sat 12 Dec'},
            })
          : jsonReply(409, {
              'error': {
                'code': 'note_changed',
                'message': 'changed since',
                'note': now,
              },
            }),
    );
    await t.enterText(find.byType(TextField), 'Serve is better');
    await t.pump();
    await t.tap(_save);
    await t.pumpAndSettle();
    expect(find.text('Serve is better'), findsOneWidget);
    expect(find.text('Volleys next.'), findsOneWidget);
    expect(
      find.text(
        'You changed this on another phone or computer, after you opened it. '
        'The note now:',
      ),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsNothing);

    await t.ensureVisible(_save);
    await t.tap(_save);
    await t.pumpAndSettle();
    expect(app.requestsTo('PUT', '$chloePage/note'), hasLength(2));
    expect(find.text('Volleys next.'), findsNothing);
    expect(t.widget<FilledButton>(_save).onPressed, isNull);
  });

  testPhone('a failed save keeps the text and says why', (t) async {
    await openChloe(t, failSave: true);
    await t.enterText(find.byType(TextField), 'Serve is better');
    await t.pump();
    await t.tap(_save);
    await t.pumpAndSettle();
    expect(find.text('test message for note_too_long'), findsOneWidget);
    expect(find.text('Serve is better'), findsOneWidget);
    expect(t.widget<FilledButton>(_save).onPressed, isNotNull);
  });

  testPhone('a new student: no note, nothing booked, no lessons', (t) async {
    final json = pageJson()
      ..['note'] = null
      ..['coming_up'] = []
      ..['history'] = {'lessons': [], 'next_page': null};
    final student = json['student'] as Map<String, dynamic>;
    student
      ..['lessons_taught'] = 0
      ..['earned'] = null
      ..['last_lesson'] = null
      ..['next_lesson'] = 'Sat 19 Dec, 9:00 am';
    await openChloe(t, json: json);
    expect(
      find.text('No lessons yet · Next lesson Sat 19 Dec, 9:00 am'),
      findsOneWidget,
    );
    expect(
      find.text('Add a note about Chloe. Only you see it.'),
      findsOneWidget,
    );
    expect(find.textContaining('Saved'), findsNothing);
    expect(find.widgetWithText(HcEmptyStateCard, 'Nothing booked'), findsOne);
    expect(find.widgetWithText(HcEmptyStateCard, 'No lessons yet'), findsOne);
  });

  testPhone('tapping a history row opens the lesson', (t) async {
    final app = await openChloe(t);
    await t.ensureVisible(find.text('Cancelled for weather'));
    await t.tap(find.text('Cancelled for weather'));
    await t.pumpAndSettle();
    expect(path(app), '/lessons/9a1c3e5f-7b2d-4e6f-8a0c-1d3e5f7a9b04');
  });

  testWidgets('with large text on a small phone nothing is cut off', (t) async {
    await t.runAsync(loadAppFonts);
    t.view.physicalSize = const Size(320, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await openChloe(t);
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    final cut = t
        .renderObjectList<RenderParagraph>(find.byType(RichText))
        .where((p) => p.didExceedMaxLines)
        .map((p) => p.text.toPlainText())
        .toList();
    expect(cut, isEmpty);
  });

  testPhone('a lesson in another year shows the year', (t) async {
    final json = pageJson();
    final rows = (json['history'] as Map<String, dynamic>)['lessons'] as List;
    (rows.first as Map<String, dynamic>)
      ..['starts_at'] = '2025-12-08T16:00:00+08:00'
      ..['ends_at'] = '2025-12-08T17:00:00+08:00';
    await openChloe(t, json: json);
    expect(find.text('Mon 8 Dec 2025'), findsOneWidget);
    expect(find.text('Sat 5 Dec'), findsOneWidget);
  });

  testPhone('typed note text stays when the coach scrolls away and back', (
    t,
  ) async {
    final json = pageJson();
    final history = json['history'] as Map<String, dynamic>;
    final row = (history['lessons'] as List).first as Map<String, dynamic>;
    history['lessons'] = [
      for (var i = 0; i < 20; i++) {...row, 'id': 'lesson-$i'},
    ];
    t.view.physicalSize = const Size(390, 700);
    await openChloe(t, json: json);
    await t.enterText(find.byType(TextField), 'Not saved yet');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    await t.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await t.pumpAndSettle();
    await t.drag(find.byType(CustomScrollView), const Offset(0, 3000));
    await t.pumpAndSettle();
    expect(find.text('Not saved yet'), findsOneWidget);
  });

  testPhone('a saved note with spaces at its ends counts as saved', (t) async {
    final app = await openChloe(
      t,
      json: pageJson()
        ..['note'] = {'text': 'Serve is better ', 'saved_on': 'Sat 12 Dec'},
    );
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsNothing);
    expect(path(app), '/students');
  });

  group('a note typed and not saved', () {
    const question = 'Leave without saving?';

    Future<TestApp> typed(WidgetTester t) async {
      final app = await openChloe(t);
      await t.enterText(find.byType(TextField), 'Serve is better');
      await t.pump();
      return app;
    }

    testPhone('Back asks first; Keep writing keeps the text', (t) async {
      final app = await typed(t);
      // So does a browser before a refresh.
      expect(TypedText.asksBeforeRefresh, isTrue);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text(question), findsOneWidget);
      await t.tap(find.text('Keep writing'));
      await t.pumpAndSettle();
      expect(path(app), '/students/$_chloe');
      expect(find.text('Serve is better'), findsOneWidget);
    });

    testPhone('Leave goes back, once, without saving', (t) async {
      final app = await typed(t);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      await t.tap(find.text('Leave'));
      await t.pumpAndSettle();
      expect(path(app), '/students');
      expect(app.requestsTo('PUT', '$chloePage/note'), isEmpty);
      expect(find.text(question), findsNothing);
      expect(TypedText.asksBeforeRefresh, isFalse);
    });

    testPhone("the phone's own Back asks too", (t) async {
      final app = await typed(t);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text(question), findsOneWidget);
      await t.tap(find.text('Leave'));
      await t.pumpAndSettle();
      expect(path(app), '/students');
    });

    testPhone("the phone's own Back asks once on a page opened by its "
        'address', (t) async {
      final app = await openChloe(t);
      final router = app.container.read(routerProvider)..go(Routes.home);
      await t.pumpAndSettle();
      router.go('/students/$_chloe');
      await t.pumpAndSettle();
      expect(router.canPop(), isFalse);
      await t.enterText(find.byType(TextField), 'Serve is better');
      await t.pump();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text(question), findsOneWidget);
      await t.tap(find.text('Leave'));
      await t.pumpAndSettle();
      expect(find.text(question), findsNothing);
      expect(path(app), '/students');
    });

    testPhone('going to another screen asks too', (t) async {
      final app = await typed(t);
      app.container.read(routerProvider).go(Routes.schedule);
      await t.pumpAndSettle();
      expect(find.text(question), findsOneWidget);
      await t.tap(find.text('Keep writing'));
      await t.pumpAndSettle();
      expect(path(app), '/students/$_chloe');
      expect(find.text('Serve is better'), findsOneWidget);
    });

    testPhone('another place tapped while it asks: one question, and Leave '
        'goes to the last place', (t) async {
      final app = await typed(t);
      app.container.read(routerProvider).go(Routes.schedule);
      await t.pumpAndSettle();
      app.container.read(routerProvider).go(Routes.wallet);
      await t.pumpAndSettle();
      expect(find.text(question), findsOneWidget);
      await t.tap(find.text('Leave'));
      await t.pumpAndSettle();
      expect(path(app), Routes.wallet);
    });

    testWidgets('on a computer the menu asks too', (t) async {
      t.view.physicalSize = const Size(1280, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final app = await typed(t);
      await t.tap(find.text('Schedule'));
      await t.pumpAndSettle();
      expect(find.text(question), findsOneWidget);
      await t.tap(find.text('Wallet'));
      await t.pumpAndSettle();
      expect(find.text(question), findsOneWidget);
      await t.tap(find.text('Leave'));
      await t.pumpAndSettle();
      expect(path(app), Routes.wallet);
    });

    testWidgets('a window that changes size asks nothing and keeps the '
        'words', (t) async {
      t.view.physicalSize = const Size(390, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final app = await typed(t);
      for (final width in [1280.0, 390.0]) {
        t.view.physicalSize = Size(width, 800);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text(question), findsNothing);
        expect(find.text('Serve is better'), findsOneWidget);
      }
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text(question), findsOneWidget);
      await t.tap(find.text('Leave'));
      await t.pumpAndSettle();
      expect(path(app), '/students');
    });

    testPhone('with nothing typed, a notice that opens one screen over '
        'another opens both', (t) async {
      final app = await openChloe(t);
      app.container.read(routerProvider)
        ..go(Routes.schedule)
        ..push(Routes.lessonLink);
      await t.pumpAndSettle();
      expect(path(app), startsWith('/lesson-link'));
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(path(app), Routes.schedule);
    });

    testPhone('being signed out does not wait for an answer', (t) async {
      final app = await typed(t);
      unawaited(
        app.container.read(sessionControllerProvider.notifier).signOut(),
      );
      await t.pumpAndSettle();
      expect(find.text(question), findsNothing);
      expect(path(app), startsWith(Routes.signIn));
    });

    testPhone('a save that fails after the coach left says so', (t) async {
      final answer = Completer<ResponseBody>();
      await openChloe(t, save: (_) => answer.future);
      await t.enterText(find.byType(TextField), 'Serve is better');
      await t.pump();
      await t.tap(_save);
      await t.pump();
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text(question), findsNothing);
      answer.complete(errorReply(500, 'down'));
      await t.pumpAndSettle();
      expect(
        find.text("Your note about Chloe wasn't saved. test message for down"),
        findsOneWidget,
      );
    });

    testPhone('a save whose answer is lost after the coach left may be '
        'saved', (t) async {
      final ask = Completer<void>();
      await openChloe(
        t,
        save: (o) async {
          await ask.future;
          return noAnswer(o);
        },
      );
      await t.enterText(find.byType(TextField), 'Serve is better');
      await t.pump();
      await t.tap(_save);
      await t.pump();
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      ask.complete();
      await t.pumpAndSettle();
      expect(
        find.text(
          "Your note about Chloe may not be saved. HiCoach's answer didn't "
          'arrive. This may have gone through, so check before you try again.',
        ),
        findsOneWidget,
      );
    });

    testPhone('words typed after Save, while it is saving, count as not '
        'saved', (t) async {
      final answer = Completer<ResponseBody>();
      await openChloe(t, save: (_) => answer.future);
      await t.enterText(find.byType(TextField), 'Serve is better');
      await t.pump();
      await t.tap(_save);
      await t.pump();
      await t.enterText(
        find.byType(TextField),
        'Serve is better. Volleys next',
      );
      await t.pump();
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text(question), findsOneWidget);
      answer.complete(errorReply(500, 'down'));
      await t.pumpAndSettle();
    });

    testPhone('nothing typed, or saved, leaves at once', (t) async {
      final app = await typed(t);
      await t.tap(_save);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text(question), findsNothing);
      expect(path(app), '/students');
    });
  });

  testPhone('coming back from a lesson coming up reads the page again', (
    t,
  ) async {
    final json = pageJson();
    final app = await openChloe(t, json: json);
    await t.tap(find.byType(HcLessonCard));
    await t.pumpAndSettle();
    expect(path(app), startsWith('/lessons/'));
    json['coming_up'] = [];
    app.container.read(routerProvider).pop();
    await t.pumpAndSettle();
    expect(find.text('Nothing booked'), findsOneWidget);
  });

  testPhone('coming back from a history lesson reads the page again, and the '
      'rows from Show more stay', (t) async {
    final json = pageJson();
    final history = json['history'] as Map<String, dynamic>;
    history['next_page'] = 2;
    final app = await openChloe(t, json: json);
    await t.tap(find.text('Show more'));
    await t.pumpAndSettle();
    expect(find.text('Cancelled by you'), findsOneWidget);
    await t.ensureVisible(find.text('Cancelled for weather'));
    await t.tap(find.text('Cancelled for weather'));
    await t.pumpAndSettle();
    expect(path(app), startsWith('/lessons/'));
    for (final row in history['lessons'] as List) {
      if ((row as Map)['outcome'] == 'Cancelled for weather') {
        row['outcome'] = 'Waived';
      }
    }
    app.container.read(routerProvider).pop();
    await t.pumpAndSettle();
    expect(find.text('Cancelled for weather'), findsNothing);
    expect(find.text('Waived'), findsOneWidget);
    expect(find.text('Cancelled by you'), findsOneWidget);
  });

  testPhone('coming back from New lesson reads the page again', (t) async {
    final json = pageJson();
    final app = await openChloe(t, json: json);
    await t.tap(find.bySemanticsLabel('New lesson for Chloe'));
    await t.pumpAndSettle();
    expect(path(app), startsWith('/lesson-link'));
    json['coming_up'] = [];
    app.container.read(routerProvider).pop();
    await t.pumpAndSettle();
    expect(find.text('Nothing booked'), findsOneWidget);
  });

  testPhone('Show more never repeats a lesson already shown', (t) async {
    final json = pageJson();
    final history = json['history'] as Map<String, dynamic>;
    history['next_page'] = 2;
    await openChloe(
      t,
      json: json,
      more: (_) => jsonReply(200, {
        'lessons': [(history['lessons'] as List).last],
        'next_page': null,
      }),
    );
    await t.tap(find.text('Show more'));
    await t.pumpAndSettle();
    expect(find.text('Show more'), findsNothing);
    expect(find.text('Cancelled for weather'), findsOneWidget);
  });

  testPhone('a note saved while Show more is read stays saved', (t) async {
    final json = pageJson();
    (json['history'] as Map<String, dynamic>)['next_page'] = 2;
    final older = Completer<void>();
    await openChloe(
      t,
      json: json,
      more: (_) => older.future.then(
        (_) => jsonReply(200, {'lessons': <Object?>[], 'next_page': null}),
      ),
    );
    await t.tap(find.text('Show more'));
    await t.pump();
    await t.enterText(find.byType(TextField), 'Serve is better');
    await t.pump();
    await t.tap(_save);
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Saved Sat 12 Dec · only you see this'), findsOneWidget);
    older.complete();
    await t.pumpAndSettle();
    expect(find.text('Show more'), findsNothing);
    expect(find.text('Saved Sat 12 Dec · only you see this'), findsOneWidget);
    expect(find.text('Serve is better'), findsOneWidget);
  });

  testPhone('words typed while the note is being saved stay in the box', (
    t,
  ) async {
    final answer = Completer<ResponseBody>();
    await openChloe(t, save: (_) => answer.future);
    await t.enterText(find.byType(TextField), 'Serve is better');
    await t.pump();
    await t.tap(_save);
    await t.pump();
    await t.enterText(find.byType(TextField), 'Serve is better. Try a match');
    await t.pump();
    answer.complete(
      jsonReply(200, {
        'note': {'text': 'Serve is better', 'saved_on': 'Sat 12 Dec'},
      }),
    );
    await t.pumpAndSettle();
    expect(find.text('Saved Sat 12 Dec · only you see this'), findsOneWidget);
    expect(find.text('Serve is better. Try a match'), findsOneWidget);
    expect(t.widget<FilledButton>(_save).enabled, isTrue);
  });

  testPhone('a save with no connection keeps the text', (t) async {
    await openChloe(t, save: offline);
    await t.enterText(find.byType(TextField), 'Serve is better');
    await t.pump();
    await t.tap(_save);
    await t.pumpAndSettle();
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Serve is better'), findsOneWidget);
    expect(t.widget<FilledButton>(_save).onPressed, isNotNull);
  });

  testPhone('an answer the app cannot read says so', (t) async {
    final json = pageJson();
    (json['history'] as Map<String, dynamic>)['next_page'] = 2;
    const message = unreadableAnswer;
    await openChloe(
      t,
      json: json,
      save: (_) => jsonReply(200, {
        'note': {'text': 5},
      }),
      more: (_) => jsonReply(200, {'lessons': 'none'}),
    );
    await t.tap(find.text('Show more'));
    await t.pumpAndSettle();
    expect(find.text(message), findsOneWidget);
    await t.pumpAndSettle(const Duration(seconds: 5));
    expect(find.text(message), findsNothing);
    await t.enterText(find.byType(TextField), 'Serve is better');
    await t.pump();
    await t.tap(_save);
    await t.pumpAndSettle();
    expect(find.text(message), findsOneWidget);
    expect(find.text('Serve is better'), findsOneWidget);
  });

  testPhone('leaving while the note saves raises no error', (t) async {
    final answer = Completer<ResponseBody>();
    final app = await openChloe(t, save: (_) => answer.future);
    await t.enterText(find.byType(TextField), 'Serve is better');
    await t.pump();
    await t.tap(_save);
    await t.pump();
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(path(app), '/students');
    answer.complete(
      jsonReply(200, {
        'note': {'text': 'Serve is better', 'saved_on': 'Sat 12 Dec'},
      }),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testPhone('screen readers can press Save and Show more', (t) async {
    final handle = t.ensureSemantics();
    final json = pageJson();
    (json['history'] as Map<String, dynamic>)['next_page'] = 2;
    await openChloe(t, json: json);
    await t.enterText(find.byType(TextField), 'Serve is better');
    await t.pump();
    for (final label in ['Save', 'Show more']) {
      expect(
        t.getSemantics(find.bySemanticsLabel(label)),
        isSemantics(isButton: true, hasTapAction: true),
        reason: label,
      );
    }
    handle.dispose();
  });
}
