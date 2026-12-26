import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/providers.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/links/group_class_screen.dart';
import 'package:hi_coach/features/links/invite_screen.dart';
import 'package:hi_coach/features/lesson/lesson_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_api.dart';
import '../support/parse_example.dart' show readExample;
import '../support/slow_answer.dart';
import 'holiday/holiday_change_screens_test.dart' as holiday;
import 'lesson/disagreement_test.dart' as disagreement;
import 'lesson/lesson_support.dart' show testPhone;
import 'lesson/student_report_test.dart' as report;
import 'links/group_class_test.dart' as classes;
import 'links/links_test.dart' as links;
import 'packages/packages_test.dart' as packages;
import 'schedule/requests_alarm_test.dart' as alarm;
import 'settings/rates_test.dart' as rates;
import 'settings/settings_screen_test.dart' as settings;
import 'setup/setup_screens_test.dart' as setup;

const tennis = '6f1d2c3a-0c55-4a8e-9d1e-2b7c5a9e1f01';
const pickleball = '9a7c4e21-3b6d-4f0a-8e5c-1d2b3c4d5e02';
const invited = '/api/v1/coach/invited_students';
const settingsPath = '/api/v1/coach/settings';

/// What the server refuses with in these tests, as the coach reads it.
final refused = find.text('test message for refused');
ResponseBody refuse([Object? _]) => errorReply(409, 'refused');

/// Coaches leave a page, or close a sheet, before a slow answer comes. What
/// they pressed is still sent, all of it; a refusal is told on the page they
/// are on now; and that page stays.
void main() {
  Future<void> home(WidgetTester t, TestApp app) => goTo(t, app, Routes.home);
  final onHome = find.text('Morning, Daniel');

  group('Invite', () {
    TestApp contactsApp({bool second = true}) => links.linksApp(
      overrides: [
        contactsPickerProvider.overrideWithValue(
          links.FakeContacts(const [
            PickedContact(name: 'Ann Lee', mobile: '+65 9876 5432'),
            PickedContact(name: 'Ben Ong', mobile: '+65 9111 2222'),
          ]),
        ),
      ],
      reply: (o) => o.method != 'POST' || o.path != invited
          ? null
          : second || (o.data as Map)['name'] == 'Ann Lee'
          ? jsonReply(201, links.inviteJson())
          : refuse(),
    );

    testPhone('every contact picked is added after leaving', (t) async {
      final app = await links.open(t, contactsApp(), Routes.invite);
      await answeredAfter(
        t,
        app,
        find.text('Add from contacts'),
        () => home(t, app),
      );
      expect(
        app.requestsTo('POST', invited).map((r) => (r.data as Map)['name']),
        ['Ann Lee', 'Ben Ong'],
      );
    });

    for (final another in [false, true]) {
      testPhone('contacts still to add stop once the sign-in has changed '
          '(${another ? 'another coach' : 'nobody'})', (t) async {
        final app = await links.open(t, contactsApp(), Routes.invite);
        await answeredAfter(
          t,
          app,
          find.text('Add from contacts'),
          () => changeSignIn(t, app, another: another),
        );
        final sent = app.requestsTo('POST', invited).single;
        expect((sent.data as Map)['name'], 'Ann Lee');
        expect(sent.headers['Authorization'], isNot('Bearer another'));
        expect(find.byType(SnackBar), findsNothing);
      });
    }

    testPhone('a contact refused after leaving is told', (t) async {
      final app = await links.open(
        t,
        contactsApp(second: false),
        Routes.invite,
      );
      await answeredAfter(
        t,
        app,
        find.text('Add from contacts'),
        () => home(t, app),
      );
      expect(find.text('Ben Ong: test message for refused'), findsOneWidget);
    });

    testPhone('a student typed in, refused after leaving, is told', (t) async {
      final app = await links.open(
        t,
        links.linksApp(reply: (o) => o.method == 'POST' ? refuse() : null),
        Routes.invite,
      );
      await links.typeIn(t, 'Name', 'Ann Lee');
      await links.typeIn(t, 'Mobile', '98765432');
      await answeredAfter(t, app, find.text('Add student'), () => home(t, app));
      expect(refused, findsOneWidget);
    });

    testPhone('a student added after leaving breaks nothing', (t) async {
      final app = await links.open(
        t,
        links.linksApp(
          reply: (o) =>
              o.method == 'POST' ? jsonReply(201, links.inviteJson()) : null,
        ),
        Routes.invite,
      );
      await links.typeIn(t, 'Name', 'Ann Lee');
      await links.typeIn(t, 'Mobile', '98765432');
      await answeredAfter(t, app, find.text('Add student'), () => home(t, app));
      expect(onHome, findsOneWidget);
    });

    testPhone('a student removed after leaving breaks nothing, and a refusal '
        'is told', (t) async {
      final app = await links.open(
        t,
        links.linksApp(reply: (o) => o.method == 'DELETE' ? refuse() : null),
        Routes.invite,
      );
      await answeredAfter(
        t,
        app,
        find.byTooltip('Remove Marcus Tan'),
        () => home(t, app),
      );
      expect(refused, findsOneWidget);
    });

    testPhone('WhatsApp opened: marked as sent after leaving', (t) async {
      final sharing = _SlowSharing();
      final app = await links.open(
        t,
        links.linksApp(
          overrides: [sharingProvider.overrideWithValue(sharing)],
          reply: (o) => o.method == 'POST'
              ? jsonReply(200, links.inviteJson(sent: true))
              : null,
        ),
        Routes.invite,
      );
      await links.tapText(t, 'Send on WhatsApp');
      await home(t, app);
      sharing.gate.complete(true);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(app.requestsTo('POST', '$invited/s1/sent'), hasLength(1));
    });

    for (final (what, reply) in [('saved', null), ('refused', refuse)]) {
      testPhone('a new address $what as its sheet closes: Invite stays', (
        t,
      ) async {
        final app = await links.open(
          t,
          links.linksApp(
            reply: (o) => o.method == 'PATCH'
                ? reply?.call() ??
                      jsonReply(200, links.inviteJson()['booking_page'])
                : null,
          ),
          Routes.invite,
        );
        await links.tapText(t, 'Change');
        await answeredAfter(
          t,
          app,
          find.text('Save'),
          () => startClosingSheet(t),
        );
        expect(find.byType(InviteScreen), findsOneWidget);
        expect(refused, what == 'refused' ? findsOneWidget : findsNothing);
      });
    }
  });

  group('A group class', () {
    TestApp lateApp({bool refuses = false}) {
      Map<String, dynamic> withLate(Map<String, dynamic> cancel) {
        final j = classes.classExample();
        (j['group_class'] as Map<String, dynamic>)['late_cancels'] = [cancel];
        return j;
      }

      return classes.classApp(
        details: withLate(classes.lateCancel),
        reply: (o) => o.method != 'POST'
            ? null
            : refuses
            ? refuse()
            : jsonReply(
                200,
                withLate({
                  ...classes.lateCancel,
                  'line': classes.chosenLine,
                  'question': null,
                  'answer_by_line': null,
                  'choices': <Map<String, dynamic>>[],
                }),
              ),
      );
    }

    const choice = r'S$60 each, the rate for 2';

    testPhone('the answer about a late cancel says it is on its way', (
      t,
    ) async {
      final app = await links.open(
        t,
        lateApp(),
        Routes.groupClass(classes.classId),
      );
      await t.ensureVisible(find.text(choice));
      final answer = slow(app);
      await t.tap(find.text(choice));
      await t.pump();
      expect(find.text('Sending…'), findsOneWidget);
      expect(find.text(choice), findsNothing);
      expect(find.text(r'S$50 each, as if Priya came'), findsOneWidget);
      answer();
      await t.pumpAndSettle();
      expect(find.text(classes.chosenLine), findsOneWidget);
    });

    testPhone('an answer saved after leaving is told', (t) async {
      final app = await links.open(
        t,
        lateApp(),
        Routes.groupClass(classes.classId),
      );
      await answeredAfter(t, app, find.text(choice), () => home(t, app));
      expect(find.text('Saved.'), findsOneWidget);
    });

    // Its page would have said it (the class's own tests).
    testPhone('a class cancelled after leaving is told', (t) async {
      final app = await links.open(
        t,
        classes.classApp(
          reply: (o) => o.method == 'POST'
              ? jsonReply(200, classes.cancelledAnswer('Class cancelled.'))
              : null,
        ),
        Routes.groupClass(classes.classId),
      );
      await links.tapText(t, 'Cancel class');
      await answeredAfter(
        t,
        app,
        find.text('Cancel this class'),
        () => home(t, app),
      );
      expect(find.text('Class cancelled.'), findsOneWidget);
    });

    testPhone('an answer refused after leaving is told', (t) async {
      final app = await links.open(
        t,
        lateApp(refuses: true),
        Routes.groupClass(classes.classId),
      );
      await answeredAfter(t, app, find.text(choice), () => home(t, app));
      expect(refused, findsOneWidget);
    });

    for (final (what, refuses) in [('saved', false), ('refused', true)]) {
      testPhone('its title $what as the sheet closes: the class stays', (
        t,
      ) async {
        final app = await links.open(
          t,
          classes.classApp(
            reply: (o) => o.method != 'PATCH'
                ? null
                : refuses
                ? refuse()
                : jsonReply(200, classes.classExample()),
          ),
          Routes.groupClass(classes.classId),
        );
        await links.tapText(t, 'Edit title and description');
        await answeredAfter(
          t,
          app,
          find.text('Save'),
          () => startClosingSheet(t),
        );
        expect(find.byType(GroupClassScreen), findsOneWidget);
        expect(refused, refuses ? findsOneWidget : findsNothing);
      });
    }

    testPhone('made after leaving: told where its link is', (t) async {
      final app = await classes.openClassForm(t, classes.classApp());
      await links.typeIn(t, 'Place', 'Kallang Tennis Centre');
      await answeredAfter(
        t,
        app,
        find.text('Create class link'),
        () => home(t, app),
      );
      expect(onHome, findsOneWidget);
      expect(
        find.text(
          'Your class is ready. Open it on Schedule to share its link.',
        ),
        findsOneWidget,
      );
    });

    testPhone('refused after leaving: told', (t) async {
      final app = await classes.openClassForm(
        t,
        classes.classApp(reply: (o) => o.method == 'POST' ? refuse() : null),
      );
      await links.typeIn(t, 'Place', 'Kallang Tennis Centre');
      await answeredAfter(
        t,
        app,
        find.text('Create class link'),
        () => home(t, app),
      );
      expect(refused, findsOneWidget);
    });
  });

  group('A lesson', () {
    for (final (what, refuses) in [('sent', false), ('refused', true)]) {
      testPhone('a problem $what as its sheet closes: the lesson stays', (
        t,
      ) async {
        final app = disagreement.app(refused: refuses ? refuse : null);
        await app.pump(t);
        app.container
            .read(routerProvider)
            .push(Routes.lesson(disagreement.lessonId));
        await t.pumpAndSettle();
        await t.tap(find.text('Report'));
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextField), 'We finished at 12.');
        await answeredAfter(
          t,
          app,
          find.text('Send'),
          () => startClosingSheet(t),
        );
        expect(find.byType(LessonScreen), findsOneWidget);
        expect(
          refuses ? refused : find.text('Sent. HiCoach looks into it.'),
          findsOneWidget,
        );
      });
    }

    testPhone("a student's report answered after leaving: Home is read again", (
      t,
    ) async {
      final app = report.weatherApp();
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.lesson(report.lessonId));
      await t.pumpAndSettle();
      var before = 0;
      await answeredAfter(t, app, find.text('Agree'), () async {
        await home(t, app);
        before = app.requestsTo('GET', '/api/v1/coach/home').length;
      });
      expect(
        app.requestsTo('GET', '/api/v1/coach/home').length,
        greaterThan(before),
      );
    });
  });

  testPhone('the alarm: snoozed after it was closed', (t) async {
    final app = alarm.alarmApp(
      requests: () => alarm.waiting(4),
      post: (_) =>
          jsonReply(200, {'snoozed_until': '2026-12-12T10:00:00+08:00'}),
    );
    await app.pump(t);
    await answeredAfter(
      t,
      app,
      find.text('Snooze for 30 minutes'),
      () async => t.tap(find.byTooltip('Close for now')),
    );
    expect(app.container.read(requestsSnoozeProvider), isNotNull);
  });

  group('A package', () {
    for (final (what, refuses) in [('saved', false), ('refused', true)]) {
      packages.testPhone('$what after leaving', (t) async {
        final app = packages.packagesApp(
          replies: {
            if (refuses)
              (
                'PATCH',
                '/api/v1/coach/packages/'
                    '${(packages.packagesWith()['packages'] as List).first['id']}',
              ): refuse,
          },
        );
        await packages.openSaved(t, app);
        await answeredAfter(
          t,
          app,
          find.byKey(const ValueKey('package-pause')),
          () => home(t, app),
        );
        expect(onHome, findsOneWidget);
        expect(refused, refuses ? findsOneWidget : findsNothing);
      });
    }
  });

  group('A holiday', () {
    testPhone('its removal refused after leaving is told', (t) async {
      final app = holiday.changeApp(deleteReply: refuse);
      await holiday.openHoliday(t, app);
      await t.tap(holiday.removeOnList());
      await t.pumpAndSettle();
      await answeredAfter(t, app, holiday.removeButton(), () => home(t, app));
      expect(refused, findsOneWidget);
    });

    testPhone('removed after leaving: told, and the page stays', (t) async {
      final app = holiday.changeApp();
      await holiday.openHoliday(t, app);
      await t.tap(holiday.removeOnList());
      await t.pumpAndSettle();
      await answeredAfter(t, app, holiday.removeButton(), () => home(t, app));
      expect(find.text('Holiday removed'), findsOneWidget);
    });
  });

  group('Settings', () {
    TestApp refusing() =>
        settings.settingsApp(replies: {('PATCH', settingsPath): refuse});

    for (final key in [
      'rule-custom-times',
      'setting-in_find_a_coach',
      'tag-court_provided',
    ]) {
      settings.testPhone('$key refused after leaving is told', (t) async {
        final app = refusing();
        await settings.openSettings(t, app);
        final tile = find.byKey(ValueKey(key));
        await settings.scrollTo(t, tile);
        await answeredAfter(t, app, tile, () => home(t, app));
        expect(refused, findsOneWidget);
      });
    }

    settings.testPhone('a rule refused after its sheet is closed is told', (
      t,
    ) async {
      final app = refusing();
      await settings.openSettings(t, app);
      await t.tap(find.byKey(const ValueKey('rule-rescheduleTimes')));
      await t.pumpAndSettle();
      await answeredAfter(
        t,
        app,
        find.text('No reschedules'),
        () => startClosingSheet(t),
      );
      expect(refused, findsOneWidget);
    });

    for (final (what, refuses) in [('saved', false), ('refused', true)]) {
      settings.testPhone('surcharges $what as the sheet closes: Settings '
          'stays', (t) async {
        final app = settings.settingsApp(
          replies: {
            ('PATCH', settingsPath): (_) =>
                refuses ? refuse() : jsonReply(200, settings.settingsWith()),
          },
        );
        await settings.openSettings(t, app);
        await t.tap(find.byKey(const ValueKey('rule-surcharges')));
        await t.pumpAndSettle();
        await answeredAfter(
          t,
          app,
          find.text('Save'),
          () => startClosingSheet(t),
        );
        expect(find.byKey(const ValueKey('rule-surcharges')), findsOneWidget);
        expect(
          refuses ? refused : find.text('Distance charge saved.'),
          findsOneWidget,
        );
      });
    }
  });

  group('Sports and rates', () {
    for (final (what, refuses) in [('saved', false), ('refused', true)]) {
      rates.testPhone('a new rate $what after leaving is told', (t) async {
        final app = rates.ratesApp(
          replies: {
            if (refuses) ('PATCH', '/api/v1/coach/sports/$tennis'): refuse,
          },
        );
        await rates.askNinety(t, app);
        await t.tap(find.byKey(const ValueKey('applies-new_bookings')));
        await t.pumpAndSettle();
        await answeredAfter(
          t,
          app,
          find.text('Save new rate'),
          () => home(t, app),
        );
        expect(
          refuses
              ? refused
              : find.textContaining(
                  r'Tennis is now S$90 an hour for new bookings.',
                ),
          findsOneWidget,
        );
      });
    }

    rates.testPhone('class rates refused after leaving are told', (t) async {
      final app = rates.ratesApp(
        replies: {('PUT', '/api/v1/coach/sports/$tennis/class_rates'): refuse},
      );
      await rates.openClassRates(t, app);
      await answeredAfter(t, app, find.text('Save rates'), () => home(t, app));
      expect(refused, findsOneWidget);
    });

    rates.testPhone('a sport that stays, refused after leaving, is told', (
      t,
    ) async {
      final app = rates.ratesApp(
        replies: {('DELETE', '/api/v1/coach/sports/$tennis'): refuse},
      );
      await rates.openRates(t, app);
      await t.tap(find.byTooltip('Stop teaching Tennis'));
      await t.pumpAndSettle();
      await answeredAfter(
        t,
        app,
        find.widgetWithText(OutlinedButton, 'Stop teaching Tennis'),
        () => home(t, app),
      );
      expect(refused, findsOneWidget);
    });

    rates.testPhone('a planned rise called off after leaving', (t) async {
      final app = rates.ratesApp();
      await rates.openRates(t, app);
      await t.tap(find.text('Call off'));
      await t.pumpAndSettle();
      await answeredAfter(t, app, find.text('Call it off'), () => home(t, app));
      expect(find.text('Rise called off. Students are told.'), findsOneWidget);
    });
  });

  group('Set-up', () {
    Map<String, dynamic> noRates() {
      final json = readExample('coach_sports')! as Map<String, dynamic>;
      for (final s in json['sports'] as List) {
        (s as Map<String, dynamic>)['hourly_rate_cents'] = null;
      }
      return json;
    }

    setup.testPhone('every first rate typed is sent after leaving', (t) async {
      final app = setup.setupApp(
        replies: {
          ('GET', '/api/v1/coach/sports'): (_) => jsonReply(200, noRates()),
          for (final id in [tennis, pickleball])
            ('PATCH', '/api/v1/coach/sports/$id'): (_) =>
                jsonReply(200, readExample('coach_sports')),
        },
      );
      await setup.open(t, app, Routes.setupRate);
      await t.enterText(find.byType(TextField).first, '80');
      await t.enterText(find.byType(TextField).last, '70');
      await answeredAfter(
        t,
        app,
        find.text('Save and continue'),
        () => home(t, app),
      );
      expect(app.requestsTo('PATCH', '/api/v1/coach/sports/$tennis').length, 1);
      expect(
        app.requestsTo('PATCH', '/api/v1/coach/sports/$pickleball').length,
        1,
      );
    });

    for (final another in [false, true]) {
      setup.testPhone('first rates still to send stop once the sign-in has '
          'changed (${another ? 'another coach' : 'nobody'})', (t) async {
        final app = setup.setupApp(
          replies: {
            ('GET', '/api/v1/coach/sports'): (_) => jsonReply(200, noRates()),
            for (final id in [tennis, pickleball])
              ('PATCH', '/api/v1/coach/sports/$id'): (_) =>
                  jsonReply(200, readExample('coach_sports')),
          },
        );
        await setup.open(t, app, Routes.setupRate);
        await t.enterText(find.byType(TextField).first, '80');
        await t.enterText(find.byType(TextField).last, '70');
        await answeredAfter(
          t,
          app,
          find.text('Save and continue'),
          () => changeSignIn(t, app, another: another),
        );
        final sent = app.adapter.requests.where((r) => r.method == 'PATCH');
        expect(sent.single.path, '/api/v1/coach/sports/$tennis');
        expect(sent.single.headers['Authorization'], isNot('Bearer another'));
        expect(find.byType(SnackBar), findsNothing);
      });
    }

    setup.testPhone('hours refused after leaving are told', (t) async {
      final app = setup.setupApp(
        replies: {('PUT', '/api/v1/coach/weekly_hours'): refuse},
      );
      await setup.open(t, app, Routes.setupHours);
      await answeredAfter(
        t,
        app,
        find.text('Save and continue'),
        () => home(t, app),
      );
      expect(refused, findsOneWidget);
    });

    setup.testPhone('a sport refused after leaving is told', (t) async {
      final app = setup.setupApp(
        replies: {('POST', '/api/v1/coach/sports'): refuse},
      );
      await setup.open(t, app, Routes.setupSport);
      await t.enterText(find.byType(TextField), 'Padel');
      await answeredAfter(t, app, find.text('Add'), () => home(t, app));
      expect(refused, findsOneWidget);
    });

    setup.testPhone('a sport removed, refused after leaving, is told', (
      t,
    ) async {
      final app = setup.setupApp(
        replies: {('DELETE', '/api/v1/coach/sports/$pickleball'): refuse},
      );
      await setup.open(t, app, Routes.setupSport);
      await t.tap(find.byTooltip('Stop teaching Pickleball'));
      await t.pumpAndSettle();
      await answeredAfter(
        t,
        app,
        find.widgetWithText(OutlinedButton, 'Stop teaching Pickleball'),
        () => home(t, app),
      );
      expect(refused, findsOneWidget);
    });
  });
}

/// WhatsApp takes a while to open.
class _SlowSharing extends links.FakeSharing {
  final gate = Completer<bool>();

  @override
  Future<bool> open(Uri uri) => gate.future;
}
