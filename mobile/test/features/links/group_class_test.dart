import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/core/widgets/label_and_value.dart';
import 'package:hi_coach/features/links/group_class_models.dart';
import 'package:hi_coach/features/links/link_form_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/button_look.dart';
import '../../support/fake_api.dart';
import '../../support/slow_answer.dart' show slow;
import '../../support/word_split.dart' show brokenWords;
import '../students/students_screen_test.dart' show loadAppFonts;
import '../../support/parse_example.dart' show readExample;
import '../lesson/lesson_support.dart';
import '../../support/small_large.dart';
import 'links_test.dart'
    show
        FakeSharing,
        boxText,
        enabled,
        field,
        linksApp,
        open,
        pickSport,
        pickleballId,
        rateNeeded,
        sentBody,
        tapText,
        tennisId,
        twoSportsReply,
        typeIn;

/// The id of the class in docs/api/examples/coach_group_class.json.
const classId = '0d6f8a44-1c2b-4e7a-9a53-6b1f2c3d4e5f';

const classesPath = '/api/v1/coach/group_classes';

/// The top of the form, which a typed box further down has scrolled away.
Future<void> toTop(WidgetTester t) async {
  await t.drag(find.byType(Scrollable).first, const Offset(0, 3000));
  await t.pumpAndSettle();
}

const rateHint = r'Type a rate up to S$1,000 an hour, such as 60.';

Map<String, dynamic> classExample({String? status}) {
  final j = deepCopy(readExample('coach_group_class')) as Map<String, dynamic>;
  if (status != null) {
    (j['group_class'] as Map<String, dynamic>)['status'] = status;
  }
  return j;
}

/// A weekly class whose price and place can change: Court 3 at Kallang, from
/// 27 Dec at the earliest. [planned] is a change made before.
Map<String, dynamic> changeableClass({
  Map<String, dynamic> planned = const {},
}) {
  final j = weeklyExample();
  final group = j['group_class'] as Map<String, dynamic>;
  group['change_terms'] = {
    'rates': group['rates'],
    'location_name': 'Kallang Tennis Centre',
    'place_id': null,
    'location_detail': 'Court 3',
    'earliest_on': '2026-12-27',
    'starts_on': null,
    'line': null,
    ...planned,
  };
  return j;
}

/// The example once anyone can find it.
Map<String, dynamic> listed() {
  final j = classExample();
  (j['group_class'] as Map<String, dynamic>)['listed'] = true;
  return j;
}

/// The example as one week of a class that repeats every Wednesday.
Map<String, dynamic> weeklyExample() {
  final j = classExample();
  (j['group_class'] as Map<String, dynamic>)
    ..['repeats_line'] = 'Every Wednesday'
    ..['cancel_choices'] = [
      {'scope': 'this_class', 'label': 'Just this class (Wed 16 Dec)'},
      {'scope': 'all_later', 'label': 'This and all future classes'},
    ];
  return j;
}

const youCancelled =
    'You cancelled this class. The students were told, and nobody was '
    'charged.';

const lateLine =
    'You get 1 penalty point, because the class is less than 24 hours away.';
const laterLine =
    'You get 1 penalty point, because the class on Wed 16 Dec is less than 24 '
    'hours away.';
const weatherLine = "No penalty point: weather cancellations don't count.";
const toldLine = 'Its 2 students are told, and nobody is charged.';

/// The coach's own reason, with its whys.
const cantMakeIt = {
  'reason': 'other',
  'label': "I'm not able to make it",
  'penalty_line': null,
  'details': [
    {'detail': 'unwell', 'label': 'Sick'},
    {'detail': 'family_emergency', 'label': 'Family emergency'},
    {'detail': 'cant_make_it', 'label': 'No longer able to make it'},
  ],
};

/// The example with two students in it, less than 2 hours before it starts:
/// cancelling asks why, and the coach's own reason gets a penalty point.
Map<String, dynamic> classWithStudents() {
  final j = classExample();
  (j['group_class'] as Map<String, dynamic>)
    ..['cancel_line'] = toldLine
    ..['cancel_choices'] = [
      {
        'scope': 'this_class',
        'label': 'Cancel this class',
        'reasons': [
          {
            'reason': 'weather',
            'label': 'Weather',
            'penalty_line': weatherLine,
            'details': <Map<String, dynamic>>[],
          },
          {...cantMakeIt, 'penalty_line': lateLine},
        ],
      },
    ];
  return j;
}

/// What cancelling answers: the class cancelled, and the sentence saying so.
Map<String, dynamic> cancelledAnswer(String said) {
  final j = classExample(status: 'cancelled');
  (j['group_class'] as Map<String, dynamic>)
    ..['can_cancel'] = false
    ..['cancel_choices'] = <Map<String, dynamic>>[]
    ..['cancelled_line'] = youCancelled;
  return j
    ..['told_names'] = <String>[]
    ..['said'] = said;
}

/// A student who cancelled an hour before, with the coach's choice about them.
const lateCancel = {
  'id': 'place-1',
  'learner_name': 'Priya Lim',
  'line': r'Priya cancelled late and pays S$50.',
  'question': 'What do the other 2 students pay?',
  'answer_by_line':
      "Choose before Wed 16 Dec, 8:00 am. If you don't, Priya still counts. "
      "You can't change your answer afterwards.",
  'choices': [
    {'counts': true, 'label': r'S$50 each, as if Priya came'},
    {'counts': false, 'label': r'S$60 each, the rate for 2'},
  ],
  'shown': '2-5000-6000',
};
const chosenLine =
    r"Priya cancelled late and pays S$50. You chose that Priya doesn't count "
    'towards the class size.';
const stoppedLine =
    'Weather stopped the class at 8:20 am. 30 min counts as played, so each '
    r'student pays S$25.';

/// What the form starts with after the coach's last class: 2 to 4 students.
const lastClass = {
  'sport_id': 's1',
  'capacity': 4,
  'min_students': 2,
  'rates': [
    {'students': 2, 'hourly_rate_cents': 6000},
    {'students': 3, 'hourly_rate_cents': 5000},
    {'students': 4, 'hourly_rate_cents': 5500},
  ],
};

/// What the form starts with before the coach's first class.
const noClassYet = {
  'sport_id': 's1',
  'capacity': null,
  'min_students': 1,
  'rates': [
    {'students': 1, 'hourly_rate_cents': 8000},
  ],
};

/// The usual rates of a coach of two sports: [lastClass] for Tennis, and 1 to
/// 3 students for Pickleball.
ResponseBody? twoSportClasses(RequestOptions o) {
  final refused = twoSportsReply(o);
  if (refused != null) return refused;
  if (o.path != '$classesPath/defaults' ||
      o.queryParameters['sport_id'] != pickleballId) {
    return null;
  }
  return jsonReply(200, {
    'sport_id': pickleballId,
    'capacity': 3,
    'min_students': 1,
    'rates': [
      {'students': 1, 'hourly_rate_cents': 7000},
      {'students': 2, 'hourly_rate_cents': 4000},
      {'students': 3, 'hourly_rate_cents': 3000},
    ],
  });
}

/// The signed-in coach's app, answering the group class calls from [reply]
/// first, then as a coach whose last class was [defaults].
TestApp classApp({
  FutureOr<ResponseBody>? Function(RequestOptions)? reply,
  Map<String, dynamic> defaults = lastClass,
  Map<String, dynamic>? details,
  List<Override> overrides = const [],
  DateTime? now,
}) => linksApp(
  overrides: overrides,
  now: now,
  reply: (o) {
    final own = reply?.call(o);
    if (own != null) return own;
    if (o.method == 'POST' && o.path == classesPath) {
      return jsonReply(201, classExample());
    }
    if (o.method != 'GET') return null;
    if (o.path == '$classesPath/defaults') return jsonReply(200, defaults);
    if (o.path == '$classesPath/check') {
      return jsonReply(200, {
        'refusal': null,
        'warnings': ['Outside your weekly hours.'],
      });
    }
    if (o.path == '$classesPath/$classId') {
      return jsonReply(200, details ?? classExample());
    }
    return null;
  },
);

/// New lesson, switched to "Group class".
Future<TestApp> openClassForm(WidgetTester t, TestApp app) async {
  await open(t, app, Routes.lessonLink);
  await tapText(t, 'Group class');
  return app;
}

Future<void> pick(WidgetTester t, String key, String choice) async {
  final box = find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byType(DropdownButtonFormField<int>),
  );
  await t.ensureVisible(box);
  await t.pumpAndSettle();
  await t.tap(box);
  await t.pumpAndSettle();
  await t.tap(find.text(choice).last);
  await t.pumpAndSettle();
}

/// Picks [choice] in the When row's dropdown called [label].
Future<void> pickWhen(WidgetTester t, String label, String choice) async {
  final box = find.descendant(
    of: find.widgetWithText(LinkDropdown<int>, label),
    matching: find.byType(DropdownButtonFormField<int>),
  );
  await t.ensureVisible(box);
  await t.pumpAndSettle();
  await t.tap(box);
  await t.pumpAndSettle();
  await t.tap(find.text(choice).last);
  await t.pumpAndSettle();
}

void main() {
  test('the group class example parses', () {
    final details = GroupClassDetails.fromJson(classExample());
    expect(details.id, classId);
    expect(details.open, isTrue);
    expect(details.rates.map((r) => r.price), [r'S$90', r'S$75', r'S$82.50']);
    expect(details.share.shown, 'hicoach.app/g/K7QM4-XP2RD');
    expect(ClassDefaults.fromJson(lastClass).rates, {
      2: 6000,
      3: 5000,
      4: 5500,
    });
    expect(ClassDefaults.fromJson(noClassYet).capacity, isNull);
    expect(details.repeatsLine, isNull);
    expect(details.students, isEmpty);
    expect(details.canCancel, isTrue);
    expect(details.cancelChoices.single.scope, 'this_class');
    expect(details.cancelChoices.single.reasons, isEmpty);
    expect(details.cancelLine, 'Nobody has joined yet, so nobody is told.');
    expect(details.cancelledLine, isNull);
  });

  test('a class with students parses its cancel reasons', () {
    final details = GroupClassDetails.fromJson(classWithStudents());
    final reasons = details.cancelChoices.single.reasons;
    expect(reasons.map((r) => r.reason), ['weather', 'other']);
    expect(reasons.first.label, 'Weather');
    expect(reasons.first.details, isEmpty);
    expect(reasons.last.details, {
      'unwell': 'Sick',
      'family_emergency': 'Family emergency',
      'cant_make_it': 'No longer able to make it',
    });
    expect(reasons.last.penaltyLine, lateLine);
    // A server from before reasons sends none.
    expect(
      GroupClassDetails.fromJson(weeklyExample()).cancelChoices.first.reasons,
      isEmpty,
    );
  });

  test('a class from a server that cannot cancel yet has no Cancel', () {
    final old = classExample();
    (old['group_class'] as Map<String, dynamic>)
      ..remove('students')
      ..remove('can_cancel')
      ..remove('cancel_choices')
      ..remove('edit_choices')
      ..remove('cancel_line')
      ..remove('cancelled_line')
      ..remove('waiting_list')
      ..remove('waiting_line')
      ..remove('listed')
      ..remove('hidden_from');
    final details = GroupClassDetails.fromJson(old);
    expect(details.canCancel, isFalse);
    expect(details.editChoices, isEmpty);
    expect(details.students, isEmpty);
    expect(details.listed, isNull);
  });

  test('a week of a weekly class says when it repeats', () {
    final details = GroupClassDetails.fromJson(weeklyExample());
    expect(details.repeatsLine, 'Every Wednesday');
    // A server from before weekly classes does not send the line.
    final old = classExample();
    (old['group_class'] as Map<String, dynamic>).remove('repeats_line');
    expect(GroupClassDetails.fromJson(old).repeatsLine, isNull);
  });

  test('a class says whose paid month covers it', () {
    final j = weeklyExample();
    (j['group_class'] as Map<String, dynamic>)['students'] = [
      {'learner_name': 'Priya', 'payer_name': null, 'pays_monthly': true},
      {'learner_name': 'Ben', 'payer_name': null},
    ];
    final details = GroupClassDetails.fromJson(j);
    expect(details.students.map((s) => s.paysMonthly), [true, false]);
  });

  group('New lesson, Group class', () {
    testPhone('switches between the two forms and keeps what was typed', (
      t,
    ) async {
      final app = await open(t, classApp(), Routes.lessonLink);
      expect(find.text('Send a lesson link'), findsOneWidget);
      // Nothing is asked about classes until the coach opens that side.
      expect(app.requestsTo('GET', '$classesPath/defaults'), isEmpty);

      await tapText(t, 'Group class');
      expect(find.text('Create a group class'), findsOneWidget);
      expect(find.text('Send a lesson link'), findsNothing);
      await typeIn(t, 'Place', 'Kallang Tennis Centre');

      await toTop(t);
      await tapText(t, 'Lesson');
      expect(find.text('Send a lesson link'), findsOneWidget);
      expect(find.text('Create a group class'), findsNothing);
      expect(find.text('Kallang Tennis Centre'), findsNothing);

      await tapText(t, 'Group class');
      expect(find.text('Kallang Tennis Centre'), findsOneWidget);
      expect(app.requestsTo('GET', '$classesPath/defaults'), hasLength(1));
    });

    testPhone("starts at the coach's next free time", (t) async {
      await openClassForm(
        t,
        classApp(
          reply: (o) => o.path == '/api/v1/coach/lesson_links/next_free'
              ? jsonReply(200, {'starts_at': '2026-12-14T17:00:00+08:00'})
              : null,
        ),
      );
      expect(find.text('Mon 14 Dec'), findsOneWidget);
      expect(find.text('5:00 to 6:00 pm'), findsOneWidget);
    });

    testPhone('starts from the last class, makes the class and shares it', (
      t,
    ) async {
      final sharing = FakeSharing();
      final app = await openClassForm(
        t,
        classApp(overrides: [sharingProvider.overrideWithValue(sharing)]),
      );
      expect(find.text('Sun 13 Dec'), findsOneWidget); // tomorrow
      expect(find.text('9:00 to 10:00 am'), findsOneWidget);
      expect(find.text('Outside your weekly hours.'), findsOneWidget);
      expect(app.requestsTo('GET', '$classesPath/check').last.queryParameters, {
        'starts_at': '2026-12-13T09:00:00+08:00',
        'duration_minutes': '60',
      });
      // The last class took 2 to 4 students.
      expect(field('1 student'), findsNothing);
      expect(find.text('60'), findsOneWidget);
      expect(find.text('50'), findsOneWidget);
      expect(find.text('55'), findsOneWidget);
      expect(
        find.textContaining('If fewer than 2 have joined by 8 pm'),
        findsOneWidget,
      );

      await typeIn(t, 'Place', 'Kallang Tennis Centre');
      await typeIn(t, 'Title', "Beginners' clinic");
      await typeIn(t, 'What the class covers', 'Grips, rallying and serving.');
      await tapText(t, 'Create class link');

      expect(sentBody(app, 'POST', classesPath), {
        'starts_at': '2026-12-13T09:00:00+08:00',
        'duration_minutes': 60,
        'location_name': 'Kallang Tennis Centre',
        'capacity': 4,
        'min_students': 2,
        'rates': [
          {'students': 2, 'hourly_rate_cents': 6000},
          {'students': 3, 'hourly_rate_cents': 5000},
          {'students': 4, 'hourly_rate_cents': 5500},
        ],
        'title': "Beginners' clinic",
        'description': 'Grips, rallying and serving.',
        'prerequisite': '',
        'listed': false,
      });
      // The class opens with "Share the link" up.
      expect(find.text("Beginners' clinic with Daniel Reyes"), findsOneWidget);
      expect(find.text('hicoach.app/g/K7QM4-XP2RD'), findsOneWidget);
      await t.tap(find.text('WhatsApp'));
      await t.pumpAndSettle();
      expect(sharing.opened.single.host, 'wa.me');
      expect(
        sharing.opened.single.queryParameters['text'],
        contains('hicoach.app/g/K7QM4-XP2RD'),
      );
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      expect(find.text('0 of 4 joined'), findsOneWidget);
      expect(find.text('Share the link'), findsOneWidget);
    });

    testPhone('the time picked is checked and sent, and a late next free time '
        "doesn't move it", (t) async {
      final free = Completer<String>();
      final app = await openClassForm(
        t,
        classApp(
          reply: (o) => o.path.endsWith('/next_free')
              ? free.future.then((at) => jsonReply(200, {'starts_at': at}))
              : null,
        ),
      );
      const picked = '2026-12-13T09:30:00+08:00';
      await pickWhen(t, 'Length', '1 h 30 min');
      await pickWhen(t, 'Start', '9:30 am');
      free.complete('2026-12-14T17:00:00+08:00');
      await t.pumpAndSettle();
      expect(find.text('9:30 to 11:00 am'), findsOneWidget);
      expect(app.requestsTo('GET', '$classesPath/check').last.queryParameters, {
        'starts_at': picked,
        'duration_minutes': '90',
      });

      await typeIn(t, 'Place', 'Kallang Tennis Centre');
      await typeIn(t, 'Court or meeting point (optional)', 'Court 3');
      // The class takes its place on every page that lists it.
      final readAgain = await holdPages(t, app);
      await tapText(t, 'Create class link');
      final body = sentBody(app, 'POST', classesPath);
      expect(
        (body['starts_at'], body['duration_minutes'], body['location_detail']),
        (picked, 90, 'Court 3'),
      );
      expect(readAgain(), ['home', 'schedule', 'requests']);
      // Schedule itself, not only the one day looked at for a class made twice.
      expect(
        app
            .requestsTo('GET', '/api/v1/coach/schedule')
            .where((r) => r.queryParameters.isEmpty),
        hasLength(greaterThan(1)),
      );
    });

    testPhone('before 8 am the class starts from tomorrow in Singapore', (
      t,
    ) async {
      // 4 am on Sat 12 Dec in Singapore, still Friday in London.
      await openClassForm(t, classApp(now: DateTime.utc(2026, 12, 11, 20)));
      expect(find.text('Sun 13 Dec'), findsOneWidget);
    });

    testPhone('a class made smaller than the fewest it runs with needs only as '
        'many as it takes', (t) async {
      final app = await openClassForm(t, classApp());
      await pick(t, 'least-4-2', '3');
      await pick(t, 'most-4', '2');
      expect(t.takeException(), isNull);
      await typeIn(t, 'Place', 'Kallang Tennis Centre');
      await tapText(t, 'Create class link');
      final body = sentBody(app, 'POST', classesPath);
      expect((body['capacity'], body['min_students']), (2, 2));
      expect(body['rates'], [
        {'students': 2, 'hourly_rate_cents': 6000},
      ]);
    });

    testPhone('an end date before a later first class goes', (t) async {
      final app = await openClassForm(t, classApp());
      await tapText(t, 'Repeats');
      await tapText(t, 'No end date');
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(find.text('Sun 7 Mar 2027'), findsOneWidget);

      await tapText(t, 'Sun 13 Dec');
      for (var month = 0; month < 3; month++) {
        await t.tap(find.byTooltip('Next month'));
        await t.pumpAndSettle();
      }
      await t.tap(find.text('10'));
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(find.text('No end date'), findsOneWidget);
      final asked = app.requestsTo('GET', '$classesPath/check').last;
      expect(asked.queryParameters['starts_at'], startsWith('2027-03-10'));
      expect(asked.queryParameters.containsKey('ends_on'), isFalse);
    });

    testPhone('a coach of one sport is not asked which', (t) async {
      final app = await openClassForm(t, classApp());
      expect(find.text('Sport'), findsNothing);
      final asked = app.requestsTo('GET', '$classesPath/defaults').single;
      expect(asked.queryParameters, isEmpty);
    });

    testPhone('a coach of two sports picks one, and its usual rates load', (
      t,
    ) async {
      final app = await openClassForm(t, classApp(reply: twoSportClasses));
      expect(find.text('Tennis'), findsOneWidget);
      expect(
        app
            .requestsTo('GET', '$classesPath/defaults')
            .map((r) => r.queryParameters['sport_id']),
        [tennisId],
      );
      expect(boxText(t, '4 students'), '55');

      await pickSport(t, 'Pickleball');
      expect(field('4 students'), findsNothing); // Pickleball takes up to 3
      expect(boxText(t, '1 student'), '70');
      expect(boxText(t, '2 students'), '40');
      expect(boxText(t, '3 students'), '30');
      expect(
        app
            .requestsTo('GET', '$classesPath/check')
            .last
            .queryParameters['sport_id'],
        pickleballId,
      );

      await typeIn(t, 'Place', 'Kallang Tennis Centre');
      await tapText(t, 'Create class link');
      final body = sentBody(app, 'POST', classesPath);
      expect((body['sport_id'], body['capacity']), (pickleballId, 3));
    });

    testPhone('a class whose answer is lost is made once, and opens Share the '
        'link', (t) async {
      var made = false;
      final app = await open(
        t,
        classApp(
          reply: (o) {
            if (o.path == '/api/v1/coach/schedule' &&
                o.queryParameters['from'] == '2026-12-13') {
              return jsonReply(200, {
                ...readExample('coach_schedule')! as Map<String, dynamic>,
                'group_classes': [
                  if (made)
                    {
                      ...classExample()['group_class'] as Map<String, dynamic>,
                      'starts_at': '2026-12-13T09:00:00+08:00',
                      'ends_at': '2026-12-13T10:00:00+08:00',
                    },
                ],
              });
            }
            if (o.method == 'POST' && o.path == classesPath) {
              made = true;
              return noAnswer(o);
            }
            return null;
          },
        ),
        Routes.lessonLink,
      );
      await tapText(t, 'Group class');
      await typeIn(t, 'Place', 'Kallang Tennis Centre');
      await tapText(t, 'Create class link');
      expect(app.requestsTo('POST', classesPath), hasLength(1));
      expect(find.text('Create a group class'), findsNothing);
      expect(app.requestsTo('GET', '$classesPath/$classId'), isNotEmpty);
    });

    /// The phone puts the app away, as when the coach opens another one.
    void hide(WidgetTester t) => [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
    ].forEach(t.binding.handleAppLifecycleStateChanged);

    void show(WidgetTester t) => [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(t.binding.handleAppLifecycleStateChanged);

    const broughtBack = 'What you wrote about the class is still here';

    testPhone('what was written about the class is back after the phone closed '
        'the app, and nothing else', (t) async {
      final app = classApp();
      await openClassForm(t, app);
      await typeIn(t, 'Place', '12 Tan Kah Kee Road');
      await typeIn(t, '2 students', '65');
      await typeIn(t, 'Title', "Beginners' clinic");
      await typeIn(t, 'What the class covers', 'Serves and volleys');
      hide(t);
      await t.pump();
      final kept = await app.classWords.read();
      expect(kept, contains('Serves and volleys'));
      expect(kept, isNot(contains('Tan Kah Kee')));
      expect(kept, isNot(contains('65')));
      show(t);

      // The app starts again on the same phone.
      final again = classApp();
      await again.classWords.write(kept!);
      await openClassForm(t, again);
      expect(find.textContaining(broughtBack), findsOneWidget);
      expect(boxText(t, 'Title'), "Beginners' clinic");
      expect(boxText(t, 'What the class covers'), 'Serves and volleys');
      expect(boxText(t, 'Place'), '');

      // Still not saved, so leaving asks, and then nothing is kept.
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tapText(t, 'Leave');
      expect(await again.classWords.read(), isNull);
    });

    for (final (why, user, age) in [
      ("another login's", 'someone-else', Duration.zero),
      ('older than a day', null, const Duration(hours: 25)),
    ]) {
      testPhone('words kept that are $why stay out of the form', (t) async {
        final app = classApp();
        await openClassForm(t, app);
        await typeIn(t, 'Title', 'Clinic');
        hide(t);
        await t.pump();
        final kept =
            jsonDecode((await app.classWords.read())!) as Map<String, dynamic>;
        show(t);
        kept['at'] = DateTime.parse(kept['at'] as String)
            .subtract(age)
            .toIso8601String();
        if (user != null) kept['user'] = user;

        final again = classApp();
        await again.classWords.write(jsonEncode(kept));
        await openClassForm(t, again);
        expect(boxText(t, 'Title'), '');
        expect(find.textContaining(broughtBack), findsNothing);
      });
    }

    testPhone('two taps on Create class link make one class, whose words are '
        'not kept as unfinished', (t) async {
      final app = await openClassForm(t, classApp());
      await typeIn(t, 'Place', 'Kallang Tennis Centre');
      await typeIn(t, 'Title', "Beginners' clinic");
      final create = find.text('Create class link');
      await t.ensureVisible(create);
      await t.pumpAndSettle();
      final button = t.getCenter(create);
      final answer = Completer<void>();
      app.adapter.hold = answer.future;
      await t.tapAt(button);
      await t.pump();
      expect(find.text('Creating…'), findsOneWidget);
      await t.tapAt(button);
      await t.pump();
      hide(t);
      await t.pump();
      // It may be made: kept, it could be made again.
      expect(await app.classWords.read(), isNull);
      show(t);
      app.adapter.hold = null;
      answer.complete();
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', classesPath), hasLength(1));
    });

    testPhone('signing out deletes what was written about a class', (t) async {
      final app = classApp();
      await openClassForm(t, app);
      await app.classWords.write('kept');
      unawaited(
        app.container.read(sessionControllerProvider.notifier).signOut(),
      );
      await t.pumpAndSettle();
      expect(await app.classWords.read(), isNull);
    });

    testPhone('rates typed for the class stay when the sport changes', (
      t,
    ) async {
      await openClassForm(t, classApp(reply: twoSportClasses));
      await typeIn(t, '2 students', '65');
      await pickSport(t, 'Pickleball');
      expect(boxText(t, '2 students'), '65');
      expect(boxText(t, '3 students'), '30');

      await pickSport(t, 'Tennis');
      expect(boxText(t, '2 students'), '65');
      expect(boxText(t, '3 students'), '50');
      expect(boxText(t, '4 students'), '55');
    });

    testPhone("a sport with no rate yet shows the server's sentence", (
      t,
    ) async {
      await openClassForm(
        t,
        classApp(reply: (o) => twoSportsReply(o, pickleballRate: null)),
      );
      await pickSport(t, 'Pickleball');
      expect(find.text(rateNeeded), findsOneWidget);
      expect(boxText(t, '2 students'), isEmpty); // not Tennis's rates
    });

    testPhone("the last class's size, read late, doesn't change the size "
        'picked', (t) async {
      final slow = Completer<void>();
      final app = await openClassForm(
        t,
        classApp(
          reply: (o) => o.path == '$classesPath/defaults'
              ? slow.future.then((_) => jsonReply(200, lastClass))
              : null,
        ),
      );
      await pickWhen(t, 'Most students', '3');
      slow.complete();
      await t.pumpAndSettle();
      expect(boxText(t, '3 students'), '50');
      expect(field('4 students'), findsNothing);
      await typeIn(t, '1 student', '80');
      await typeIn(t, 'Place', 'Kallang');
      await tapText(t, 'Create class link');
      expect(sentBody(app, 'POST', classesPath)['capacity'], 3);
    });

    testPhone("a late answer about the last sport doesn't fill the boxes", (
      t,
    ) async {
      final app = await openClassForm(t, classApp(reply: twoSportClasses));
      final answer = Completer<void>();
      app.adapter.hold = answer.future;
      for (final sport in ['Pickleball', 'Tennis']) {
        await t.tap(find.byType(DropdownButtonFormField<String>));
        await t.pump(const Duration(seconds: 1));
        await t.tap(find.text(sport).last);
        await t.pump(const Duration(seconds: 1));
      }
      answer.complete();
      await t.pumpAndSettle();
      expect(boxText(t, '2 students'), '60');
      expect(boxText(t, '4 students'), '55');
    });

    testPhone('the sport picked is the same on both sides', (t) async {
      final app = await openClassForm(t, classApp(reply: twoSportClasses));
      await tapText(t, 'Lesson');
      await pickSport(t, 'Pickleball');
      await tapText(t, 'Group class');
      expect(find.text('Pickleball'), findsOneWidget);
      expect(boxText(t, '2 students'), '40');
      await typeIn(t, 'Place', 'Kallang Tennis Centre');
      await tapText(t, 'Create class link');
      expect(sentBody(app, 'POST', classesPath)['sport_id'], pickleballId);
    });

    testPhone('a class can be opened to anyone, with what they need first', (
      t,
    ) async {
      final app = await openClassForm(t, classApp());
      expect(
        find.text('The class is not on your booking page.'),
        findsOneWidget,
      );
      await tapText(t, 'Anyone');
      expect(
        find.textContaining('Such as "Can hit 10 rallies in a row".'),
        findsOneWidget,
      );
      await typeIn(t, 'What students need first', 'Can serve');
      await typeIn(t, 'Place', 'Kallang Tennis Centre');
      await tapText(t, 'Create class link');
      final body = sentBody(app, 'POST', classesPath);
      expect((body['listed'], body['prerequisite']), (true, 'Can serve'));
    });

    testPhone('the weeks left out go back as shown, and when they have changed '
        'the form shows the new ones', (t) async {
      var weeks = 0;
      final app = await openClassForm(
        t,
        classApp(
          reply: (o) {
            if (o.method == 'POST') return errorReply(409, 'shown_changed');
            if (o.path != '$classesPath/check') return null;
            weeks++;
            return jsonReply(200, {
              'refusal': null,
              'warnings': ['Week $weeks is skipped.'],
              'shown': 'weeks $weeks',
            });
          },
        ),
      );
      await typeIn(t, 'Place', 'Kallang Tennis Centre');
      final had = weeks;
      await tapText(t, 'Create class link');
      expect(sentBody(app, 'POST', classesPath)['shown'], 'weeks $had');
      expect(find.text('test message for shown_changed'), findsOneWidget);
      expect(find.text('Week ${had + 1} is skipped.'), findsOneWidget);
    });

    testPhone('a first class needs a place and a rate for every size', (
      t,
    ) async {
      final app = await openClassForm(
        t,
        classApp(
          defaults: noClassYet,
          reply: (o) => o.method == 'POST' && o.path == classesPath
              ? errorReply(409, 'time_taken')
              : null,
        ),
      );
      // The coach's hourly rate for one student; the other sizes are empty.
      expect(find.text('80'), findsOneWidget);
      expect(
        find.textContaining('If nobody has joined by 8 pm'),
        findsOneWidget,
      );

      await tapText(t, 'Create class link');
      expect(find.text('Type the place.'), findsOneWidget);
      await typeIn(t, 'Place', 'Kallang Tennis Centre');
      expect(find.text('Type the place.'), findsNothing);
      await tapText(t, 'Create class link');
      expect(find.text('Type a rate for every class size.'), findsOneWidget);
      expect(find.text(rateHint), findsNWidgets(3));
      expect(app.requestsTo('POST', classesPath), isEmpty);

      await typeIn(t, '2 students', '60');
      await typeIn(t, '3 students', '50');
      await typeIn(t, '4 students', '55.50');
      await t.pump();
      expect(find.text(rateHint), findsNothing);
      await tapText(t, 'Create class link');
      final body = sentBody(app, 'POST', classesPath);
      expect(body['min_students'], 1);
      expect(body['rates'], [
        {'students': 1, 'hourly_rate_cents': 8000},
        {'students': 2, 'hourly_rate_cents': 6000},
        {'students': 3, 'hourly_rate_cents': 5000},
        {'students': 4, 'hourly_rate_cents': 5550},
      ]);
      // The API's sentence shows, and the form stays.
      expect(find.text('test message for time_taken'), findsOneWidget);
      await toTop(t);
      expect(find.text('Create a group class'), findsOneWidget);
    });

    testPhone('the rate box the coach is in says what they receive from each '
        'student', (t) async {
      final app = await openClassForm(t, classApp());
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      // What was asked about a class's rates (the Lesson side asks about its
      // own rate box).
      Iterable<Map<String, dynamic>> asked() => app
          .requestsTo('GET', priceAdvicePath)
          .map((r) => r.queryParameters)
          .where((q) => q['per'] == 'student');
      // The rates of the last class are in the boxes; none is being changed.
      expect(asked(), isEmpty);

      await t.ensureVisible(field('3 students'));
      await t.pumpAndSettle();
      await t.tap(field('3 students'));
      await t.pumpAndSettle();
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(asked().single, {'rate_cents': '5000', 'per': 'student'});
      expect(find.text(r'To receive S$80, charge S$85.'), findsOneWidget);

      await tapText(t, r'Use S$85');
      expect(t.widget<TextField>(field('3 students')).controller!.text, '85');
      // Only that row: moving to another box moves the lines.
      await t.ensureVisible(field('2 students'));
      await t.pumpAndSettle();
      await t.tap(field('2 students'));
      await t.pumpAndSettle();
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(find.text(r'To receive S$80, charge S$85.'), findsOneWidget);
      expect(asked().last, {'rate_cents': '6000', 'per': 'student'});
    });

    testPhone('a smaller class asks for fewer rates', (t) async {
      final app = await openClassForm(t, classApp(defaults: noClassYet));
      expect(field('4 students'), findsOneWidget);
      await pick(t, 'most-4', '2');
      expect(field('2 students'), findsOneWidget);
      expect(field('3 students'), findsNothing);
      expect(field('4 students'), findsNothing);

      await typeIn(t, 'Place', 'Kallang Tennis Centre');
      await typeIn(t, '2 students', '60');
      await tapText(t, 'Create class link');
      final body = sentBody(app, 'POST', classesPath);
      expect(body['capacity'], 2);
      expect(body['rates'], [
        {'students': 1, 'hourly_rate_cents': 8000},
        {'students': 2, 'hourly_rate_cents': 6000},
      ]);
    });

    testPhone('a weekly class repeats until stopped, or to an end date', (
      t,
    ) async {
      final app = await openClassForm(t, classApp());
      Map<String, dynamic> lastCheck() =>
          app.requestsTo('GET', '$classesPath/check').last.queryParameters;
      expect(find.text('Off: one class.'), findsOneWidget);
      expect(
        find.textContaining('Other students can still book this time'),
        findsOneWidget,
      );

      await tapText(t, 'Repeats');
      expect(
        find.text('Every week on Sundays, from Sun 13 Dec.'),
        findsOneWidget,
      );
      expect(find.text('First class'), findsOneWidget);
      expect(
        find.text('The class runs every week until you stop it.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('This time is held for the class every week'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          "that week's class is cancelled and nobody is charged.",
        ),
        findsOneWidget,
      );
      expect(lastCheck(), {
        'starts_at': '2026-12-13T09:00:00+08:00',
        'duration_minutes': '60',
        'repeats': 'true',
      });

      // The end date starts 12 weeks after the first class.
      await tapText(t, 'No end date');
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(find.text('Sun 7 Mar 2027'), findsOneWidget);
      expect(lastCheck()['ends_on'], '2027-03-07');

      await tapText(t, 'Remove the end date');
      expect(find.text('No end date'), findsOneWidget);
      expect(lastCheck().containsKey('ends_on'), isFalse);

      await tapText(t, 'No end date');
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      await typeIn(t, 'Place', 'Kallang Tennis Centre');
      // The class declines the requests for its time.
      final requestsRead = await holdRequests(t, app);
      final before = requestsRead();
      await tapText(t, 'Create class link');
      expect(requestsRead(), before + 1);
      final body = sentBody(app, 'POST', classesPath);
      expect(body['repeats'], isTrue);
      expect(body['ends_on'], '2027-03-07');
      expect(body['starts_at'], '2026-12-13T09:00:00+08:00');
    });

    testPhone('a class made too late to be checked says it runs with however '
        'many join', (t) async {
      String? check;
      await openClassForm(
        t,
        classApp(
          defaults: {...lastClass, 'min_students': 2},
          reply: (o) => o.path == '$classesPath/check'
              ? jsonReply(200, {
                  'refusal': null,
                  'warnings': <String>[],
                  'too_few_check': check,
                })
              : null,
        ),
      );
      expect(
        find.text(
          "It's too late to check for too few students, so this class runs "
          'with however many join.',
        ),
        findsOneWidget,
      );

      check = '2 hours before it starts';
      await tapText(t, 'Repeats');
      expect(find.textContaining('too late'), findsNothing);
      await tapText(t, 'Repeats');
      expect(
        find.text(
          'If fewer than 2 have joined by 2 hours before it starts, the class '
          'is cancelled and nobody is charged.',
        ),
        findsOneWidget,
      );
    });

    // Spec, "Paying": a group class is paid per class, never by the month.
    testPhone('a weekly class asks for no monthly price', (t) async {
      final app = await openClassForm(t, classApp());
      await tapText(t, 'Repeats');
      expect(find.textContaining('month'), findsNothing);
      await typeIn(t, 'Place', 'Kallang Tennis Centre');
      await tapText(t, 'Create class link');
      expect(
        sentBody(app, 'POST', classesPath).containsKey('monthly_price_cents'),
        isFalse,
      );
    });

    testPhone('a time the coach cannot use shows why', (t) async {
      await openClassForm(
        t,
        classApp(
          reply: (o) => o.path == '$classesPath/check'
              ? jsonReply(200, {
                  'refusal': {
                    'code': 'time_taken',
                    'message': 'You already have a lesson then.',
                  },
                  'warnings': <String>[],
                })
              : null,
        ),
      );
      expect(find.text('You already have a lesson then.'), findsOneWidget);
      expect(enabled(t, 'Create class link'), isFalse);
    });
  });

  group('the group class screen', () {
    testPhone('shows the class as the API returns it', (t) async {
      final sharing = FakeSharing();
      await open(
        t,
        classApp(overrides: [sharingProvider.overrideWithValue(sharing)]),
        Routes.groupClass(classId),
      );
      expect(find.text("Beginners' clinic"), findsOneWidget);
      expect(find.text('Wed 16 Dec, 8:00 to 9:30 am'), findsOneWidget);
      expect(find.text('Kallang Tennis Centre'), findsOneWidget);
      expect(find.text('0 of 4 joined'), findsOneWidget);
      expect(find.textContaining('Needs at least 2 students.'), findsOneWidget);
      expect(find.text('2 students'), findsOneWidget);
      expect(find.text(r'S$90 each'), findsOneWidget);
      expect(find.text(r'S$60 an hour'), findsOneWidget);
      expect(find.text(r'S$82.50 each'), findsOneWidget);
      expect(find.text('Grips, rallying and serving.'), findsOneWidget);
      expect(find.text('Bring a racket.'), findsOneWidget);
      // Opened from a list, the share sheet waits for the button.
      expect(find.text('Copy'), findsNothing);

      await tapText(t, 'Share the link');
      await t.tap(find.text('Copy'));
      await t.pumpAndSettle();
      expect(sharing.copied, ['https://hicoach.app/g/K7QM4-XP2RD']);
    });

    testPhone('a class of 1 hour says each price once', (t) async {
      final details = classExample();
      final rates = (details['group_class'] as Map<String, dynamic>)['rates'];
      for (final rate in rates as List<dynamic>) {
        (rate as Map<String, dynamic>)['price'] = rate['hourly_rate'];
      }
      await open(t, classApp(details: details), Routes.groupClass(classId));
      expect(find.text(r'S$60 each'), findsOneWidget);
      expect(find.textContaining('an hour'), findsNothing);
    });

    testPhone('a week of a weekly class says when it repeats', (t) async {
      await open(
        t,
        classApp(details: weeklyExample()),
        Routes.groupClass(classId),
      );
      expect(find.text('Wed 16 Dec, 8:00 to 9:30 am'), findsOneWidget);
      expect(find.text('Every Wednesday'), findsOneWidget);
      expect(
        find.textContaining("in that week's class when it starts"),
        findsOneWidget,
      );
    });

    testPhone('a class that has ended says so and has no link to share', (
      t,
    ) async {
      final ended = classExample();
      (ended['group_class'] as Map<String, dynamic>)
        ..['can_share'] = false
        ..['joined_line'] = '2 of 4 joined'
        ..['rates'] = <Object>[]
        ..['lines'] = [r'This class has ended. Each student pays S$50.'];
      await open(t, classApp(details: ended), Routes.groupClass(classId));
      expect(find.text('2 of 4 joined'), findsOneWidget);
      expect(
        find.text(r'This class has ended. Each student pays S$50.'),
        findsOneWidget,
      );
      expect(find.text('Share the link'), findsNothing);
      expect(find.text('What each student pays'), findsNothing);
    });

    testPhone('a class of an earlier year says its year', (t) async {
      final old = classExample();
      (old['group_class'] as Map<String, dynamic>)
        ..['starts_at'] = '2025-12-10T08:00:00+08:00'
        ..['ends_at'] = '2025-12-10T09:30:00+08:00';
      await open(t, classApp(details: old), Routes.groupClass(classId));
      expect(find.text('Wed 10 Dec 2025, 8:00 to 9:30 am'), findsOneWidget);
    });

    testPhone('a class whose time was booked first has no link to share', (
      t,
    ) async {
      await open(
        t,
        classApp(details: classExample(status: 'taken')),
        Routes.groupClassShare(classId),
      );
      expect(
        find.textContaining('A student booked this time before anyone joined'),
        findsOneWidget,
      );
      expect(find.text('Share the link'), findsNothing);
      expect(find.text('Copy'), findsNothing);
    });

    testPhone('lists who is in the class, and who pays for a child', (t) async {
      final details = classExample();
      (details['group_class'] as Map<String, dynamic>)['students'] = [
        {'learner_name': 'Marcus Tan', 'payer_name': null},
        {'learner_name': 'Chloe', 'payer_name': 'Lisa Moh'},
        {
          'learner_name': 'Ethan',
          'learner_age': '7 this year',
          'payer_name': 'Lisa Moh',
        },
      ];
      await open(t, classApp(details: details), Routes.groupClass(classId));
      expect(find.text("Who's in it"), findsOneWidget);
      expect(find.text('Marcus Tan'), findsOneWidget);
      expect(find.text('Chloe'), findsOneWidget);
      // A child whose birth year is known shows the age they reach this year.
      expect(find.text('Ethan, 7 this year'), findsOneWidget);
      expect(find.text('Lisa Moh pays'), findsNWidgets(2));
    });

    testPhone(
      "says whose paid month covers the class, and who paid a child's",
      (t) async {
        final details = weeklyExample();
        (details['group_class'] as Map<String, dynamic>)['students'] = [
          {'learner_name': 'Priya', 'payer_name': null, 'pays_monthly': true},
          {
            'learner_name': 'Chloe',
            'payer_name': 'Lisa Moh',
            'pays_monthly': true,
          },
        ];
        await open(t, classApp(details: details), Routes.groupClass(classId));
        expect(find.text('Pays monthly'), findsOneWidget);
        expect(find.text('Lisa Moh pays monthly'), findsOneWidget);
      },
    );

    testPhone('says beside a name that the place is not paid yet', (t) async {
      final details = classExample();
      (details['group_class'] as Map<String, dynamic>)['students'] = [
        {'learner_name': 'Marcus Tan', 'payer_name': null, 'unpaid_line': null},
        {
          'learner_name': 'Chloe',
          'payer_name': 'Lisa Moh',
          'unpaid_line': 'Not paid yet',
        },
      ];
      await open(t, classApp(details: details), Routes.groupClass(classId));
      final said = t.getCenter(find.text('Not paid yet'));
      expect(said.dy, closeTo(t.getCenter(find.text('Chloe')).dy, 2));
      expect(said.dx, greaterThan(t.getCenter(find.text('Chloe')).dx));
    });

    testPhone('says under a name what the bank did with a payment', (t) async {
      const said =
          'Lisa disputed this payment and the bank took it back. S\$60 is off '
          'your wallet, and goes back if the dispute is won.';
      final details = classExample();
      (details['group_class'] as Map<String, dynamic>)['students'] = [
        {
          'learner_name': 'Chloe',
          'payer_name': 'Lisa Moh',
          'dispute_line': said,
        },
        {'learner_name': 'Marcus Tan', 'payer_name': null},
      ];
      await open(t, classApp(details: details), Routes.groupClass(classId));
      final line = t.getCenter(find.text(said)).dy;
      expect(line, greaterThan(t.getCenter(find.text('Lisa Moh pays')).dy));
      expect(line, lessThan(t.getCenter(find.text('Marcus Tan')).dy));
    });

    testPhone('Cancel class asks first, then says who was told', (t) async {
      final app = await open(
        t,
        classApp(
          reply: (o) => o.method == 'POST' && o.path.endsWith('/cancel')
              ? jsonReply(200, cancelledAnswer('Class cancelled.'))
              : null,
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Cancel class');
      expect(find.text('Cancel this class?'), findsOneWidget);
      expect(
        find.text('Nobody has joined yet, so nobody is told.'),
        findsOneWidget,
      );

      expectWayOut(t, 'Keep the class');
      expectDangerButton(t, 'Cancel this class');
      // Keeping the class sends nothing.
      await tapText(t, 'Keep the class');
      expect(app.requestsTo('POST', '$classesPath/$classId/cancel'), isEmpty);

      await tapText(t, 'Cancel class');
      await tapText(t, 'Cancel this class');
      expect(sentBody(app, 'POST', '$classesPath/$classId/cancel'), {
        'scope': 'this_class',
      });
      // Said once: the page says it, so no bar does.
      expect(find.text('Class cancelled.'), findsNothing);
      expect(find.text(youCancelled), findsOneWidget);
      expect(find.text('Cancel class'), findsNothing);
      expect(find.text('Share the link'), findsNothing);
    });

    testPhone('Schedule is read again once a class opened from it is '
        'cancelled', (t) async {
      const schedule = '/api/v1/coach/schedule';
      final app = classApp(
        reply: (o) => o.method == 'POST' && o.path.endsWith('/cancel')
            ? jsonReply(200, cancelledAnswer('Class cancelled.'))
            : null,
      );
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.schedule);
      await t.pumpAndSettle();
      app.container.read(routerProvider).push(Routes.groupClass(classId));
      await t.pumpAndSettle();
      final had = app.requestsTo('GET', schedule).length;
      await tapText(t, 'Cancel class');
      await tapText(t, 'Cancel this class');
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', schedule).length, greaterThan(had));
    });

    testPhone('a class with students asks why, with an optional detail', (
      t,
    ) async {
      const said =
          'Class cancelled. Marcus Tan and Priya Lim have been told. You got '
          '1 penalty point.';
      final app = await open(
        t,
        classApp(
          details: classWithStudents(),
          reply: (o) => o.method == 'POST' && o.path.endsWith('/cancel')
              ? jsonReply(200, cancelledAnswer(said))
              : null,
        ),
        Routes.groupClass(classId),
      );
      final cancel = find.widgetWithText(OutlinedButton, 'Cancel class').last;
      await tapText(t, 'Cancel class');
      expect(find.text('Why are you cancelling?'), findsOneWidget);
      expect(find.text('Cancel this class?'), findsNothing);
      // The coach's own reason is chosen to start with: its penalty point is
      // said first, and the class can be cancelled with no why.
      expect(find.text(toldLine), findsOneWidget);
      expect(find.text(lateLine), findsOneWidget);
      expect(find.text('Your students and HiCoach see this.'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(t.widget<OutlinedButton>(cancel).onPressed, isNotNull);

      await tapText(t, 'Weather');
      expect(find.text(weatherLine), findsOneWidget);
      expect(find.text(lateLine), findsNothing);
      expect(find.text('Why? (optional)'), findsNothing);
      expect(t.widget<OutlinedButton>(cancel).onPressed, isNotNull);

      await tapText(t, "I'm not able to make it");
      await tapText(t, 'Sick');
      await t.ensureVisible(cancel);
      await t.tap(cancel);
      await t.pumpAndSettle();
      expect(sentBody(app, 'POST', '$classesPath/$classId/cancel'), {
        'scope': 'this_class',
        'reason': 'other',
        'detail': 'unwell',
      });
      expect(find.text(youCancelled), findsOneWidget);
      expect(find.text(said), findsNothing);
    });

    testPhone('a penalty point since: nothing is cancelled, and the sheet '
        'opens again with it and what was picked', (t) async {
      var changed = false;
      final app = await open(
        t,
        classApp(
          reply: (o) {
            if (o.method == 'POST' && o.path.endsWith('/cancel')) {
              if (changed) {
                return jsonReply(200, cancelledAnswer('Class cancelled.'));
              }
              changed = true;
              return errorReply(409, 'shown_changed');
            }
            if (o.method != 'GET' || o.path != '$classesPath/$classId') {
              return null;
            }
            final j = classWithStudents();
            (((j['group_class'] as Map)['cancel_choices'] as List)[0]
                as Map)['reasons'] = [
              {
                ...cantMakeIt,
                'penalty_line': changed ? lateLine : null,
                'shown': changed ? '1' : '0',
              },
            ];
            return jsonReply(200, j);
          },
        ),
        Routes.groupClass(classId),
      );
      final cancel = find.widgetWithText(OutlinedButton, 'Cancel class').last;
      await tapText(t, 'Cancel class');
      await tapText(t, 'Sick');
      expect(find.text(lateLine), findsNothing);
      await t.ensureVisible(cancel);
      await t.tap(cancel);
      await t.pumpAndSettle();
      expect(find.text('test message for shown_changed'), findsOneWidget);
      expect(find.text(lateLine), findsOneWidget);
      await t.ensureVisible(cancel);
      await t.tap(cancel);
      await t.pumpAndSettle();
      expect(
        [
          for (final r in app.requestsTo(
            'POST',
            '$classesPath/$classId/cancel',
          ))
            r.data,
        ],
        [
          for (final shown in ['0', '1'])
            {
              'scope': 'this_class',
              'reason': 'other',
              'detail': 'unwell',
              'shown': shown,
            },
        ],
      );
      expect(find.text(youCancelled), findsOneWidget);
    });

    testPhone('weather sends no why, even after one was picked', (t) async {
      final app = await open(
        t,
        classApp(
          details: classWithStudents(),
          reply: (o) => o.method == 'POST' && o.path.endsWith('/cancel')
              ? jsonReply(200, cancelledAnswer('Class cancelled.'))
              : null,
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Cancel class');
      await tapText(t, 'Family emergency');
      await tapText(t, 'Weather');
      await t.tap(find.widgetWithText(OutlinedButton, 'Cancel class').last);
      await t.pumpAndSettle();
      expect(sentBody(app, 'POST', '$classesPath/$classId/cancel'), {
        'scope': 'this_class',
        'reason': 'weather',
      });
    });

    testPhone('a weekly class with students asks which, then why', (t) async {
      final details = weeklyExample();
      (details['group_class'] as Map<String, dynamic>)['cancel_choices'] = [
        {
          'scope': 'this_class',
          'label': 'Just this class (Wed 16 Dec)',
          'reasons': [cantMakeIt],
        },
        {
          'scope': 'all_later',
          'label': 'This and all future classes',
          'reasons': [cantMakeIt],
        },
      ];
      final app = await open(
        t,
        classApp(
          details: details,
          reply: (o) => o.method == 'POST' && o.path.endsWith('/cancel')
              ? jsonReply(200, cancelledAnswer('Cancelled.'))
              : null,
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Cancel class');
      // Neither answer cancels anything yet: the smaller change is the main
      // button, and the other is an ordinary one, not red.
      final just = find.widgetWithText(
        FilledButton,
        'Just this class (Wed 16 Dec)',
      );
      expect(just, findsOneWidget);
      expectOtherChoice(t, 'This and all future classes');
      await tapText(t, 'This and all future classes');
      expect(find.text('Why are you cancelling?'), findsOneWidget);
      expect(
        find.text("Beginners' clinic · This and all future classes"),
        findsOneWidget,
      );
      expect(app.requestsTo('POST', '$classesPath/$classId/cancel'), isEmpty);
      await tapText(t, 'Cancel classes');
      expect(sentBody(app, 'POST', '$classesPath/$classId/cancel'), {
        'scope': 'all_later',
        'reason': 'other',
      });
    });

    testPhone('a week of a weekly class asks which classes to cancel', (
      t,
    ) async {
      await t.runAsync(loadAppFonts);
      const said = 'This class and all future ones are cancelled.';
      final app = await open(
        t,
        classApp(
          details: weeklyExample(),
          reply: (o) => o.method == 'POST' && o.path.endsWith('/cancel')
              ? jsonReply(200, cancelledAnswer(said))
              : null,
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Cancel class');
      expect(find.text('Cancel which classes?'), findsOneWidget);
      expect(find.text("Beginners' clinic, every Wednesday"), findsOneWidget);
      expect(
        find.text('Nobody has joined yet, so nobody is told.'),
        findsOneWidget,
      );
      // Nobody is in it, so either answer cancels at once and looks it.
      for (final answer in [
        'Just this class (Wed 16 Dec)',
        'This and all future classes',
      ]) {
        expectDangerButton(t, answer);
      }

      // Taller than the phone, it scrolls to every answer.
      await smallPhoneLargeText(t);
      await t.ensureVisible(find.text('Keep the class'));
      await t.pumpAndSettle();
      expect(find.text('Keep the class').hitTestable(), findsOneWidget);
      await t.ensureVisible(find.text('This and all future classes'));
      await t.pumpAndSettle();
      await tapText(t, 'This and all future classes');
      expect(sentBody(app, 'POST', '$classesPath/$classId/cancel'), {
        'scope': 'all_later',
      });
      expect(find.text(said), findsOneWidget);
    });

    testPhone('long names in a class stay whole with large text', (t) async {
      await t.runAsync(loadAppFonts);
      const names = ['Karthik Venkataraghavan', 'Anjali Krishnamoorthy'];
      final json = weeklyExample();
      (json['group_class'] as Map<String, dynamic>)['students'] = [
        for (final (i, name) in names.indexed)
          {
            'learner_id': 'L$i',
            'learner_name': name,
            'learner_age': null,
            'payer_name': null,
            'pays_monthly': false,
            'unpaid_line': i == 0 ? 'Not paid yet' : null,
            'dispute_line': null,
          },
      ];
      await open(t, classApp(details: json), Routes.groupClass(classId));
      await smallPhoneLargeText(t);
      for (final name in names) {
        await t.scrollUntilVisible(
          find.text(name),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(brokenWords(t).where((w) => w.contains(name)), isEmpty);
      }
    });

    testPhone('a class that can no longer be cancelled says why', (t) async {
      await open(
        t,
        classApp(
          reply: (o) => o.method == 'POST' && o.path.endsWith('/cancel')
              ? errorReply(409, 'class_started')
              : null,
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Cancel class');
      await tapText(t, 'Cancel this class');
      expect(find.text('test message for class_started'), findsOneWidget);
    });

    testPhone('with large text a price stands in line under its label', (
      t,
    ) async {
      await t.runAsync(loadAppFonts);
      await open(t, classApp(), Routes.groupClass(classId));
      await smallPhoneLargeText(t);
      final students = find.text('2 students');
      await t.ensureVisible(students);
      final row = find.ancestor(
        of: students,
        matching: find.byType(HcLabelAndValue),
      );
      final lines = find.descendant(of: row, matching: find.byType(Text));
      expect(lines, findsNWidgets(3));
      expect({
        for (var i = 0; i < 3; i++) t.getTopLeft(lines.at(i)).dx,
      }, hasLength(1));
    });

    testPhone('a cancelled class says why it is not happening', (t) async {
      const why =
          'Cancelled: fewer than 2 students had joined by 8 pm the night '
          'before. Nobody was charged.';
      final details = classExample(status: 'cancelled');
      (details['group_class'] as Map<String, dynamic>)
        ..['cancel_choices'] = <Map<String, dynamic>>[]
        ..['cancelled_line'] = why;
      await open(t, classApp(details: details), Routes.groupClass(classId));
      expect(find.text(why), findsOneWidget);
      expect(find.text('Cancel class'), findsNothing);
      expect(find.text('What each student pays'), findsNothing);
    });

    testPhone('a class that does not load can be tried again', (t) async {
      var fail = true;
      await open(
        t,
        classApp(
          reply: (o) => fail && o.path == '$classesPath/$classId'
              ? errorReply(500, 'server_error')
              : null,
        ),
        Routes.groupClass(classId),
      );
      expect(find.text("Couldn't load this class."), findsOneWidget);
      fail = false;
      await tapText(t, 'Try again');
      expect(find.text("Beginners' clinic"), findsOneWidget);
    });

    testPhone("a class that isn't the coach's leads to the schedule", (
      t,
    ) async {
      await open(
        t,
        classApp(
          reply: (o) => o.path == '$classesPath/$classId'
              ? errorReply(404, 'not_found')
              : null,
        ),
        Routes.groupClass(classId),
      );
      expect(find.text('test message for not_found'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      await tapText(t, 'Go to your schedule');
      expect(find.text('test message for not_found'), findsNothing);
      expect(find.text('Schedule'), findsWidgets);
    });

    testPhone('asks what the others pay when a student cancels late', (
      t,
    ) async {
      final details = classExample();
      (details['group_class'] as Map<String, dynamic>)['late_cancels'] = [
        lateCancel,
      ];
      final answered = classExample();
      (answered['group_class'] as Map<String, dynamic>)['late_cancels'] = [
        {
          ...lateCancel,
          'line': chosenLine,
          'question': null,
          'answer_by_line': null,
          'choices': <Map<String, dynamic>>[],
        },
      ];
      final path = '$classesPath/$classId/late_cancels/place-1';
      final app = await open(
        t,
        classApp(
          details: details,
          reply: (o) => o.method == 'POST' ? jsonReply(200, answered) : null,
        ),
        Routes.groupClass(classId),
      );
      expect(find.text(r'Priya cancelled late and pays S$50.'), findsOneWidget);
      expect(find.text('What do the other 2 students pay?'), findsOneWidget);
      expect(find.text(r'S$50 each, as if Priya came'), findsOneWidget);

      await tapText(t, r'S$60 each, the rate for 2');
      expect(sentBody(app, 'POST', path), {
        'counts': false,
        'shown': '2-5000-6000',
      });
      expect(find.text(chosenLine), findsOneWidget);
      expect(find.text('What do the other 2 students pay?'), findsNothing);
    });

    testPhone('changes the title and what the class covers', (t) async {
      final app = await open(
        t,
        classApp(
          reply: (o) {
            if (o.method != 'PATCH') return null;
            final j = classExample();
            (j['group_class'] as Map<String, dynamic>)['title'] =
                'Serve clinic';
            return jsonReply(200, j);
          },
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Edit title and description');
      // Already filled in, and a one-off class doesn't ask which classes.
      expect(find.widgetWithText(TextField, "Beginners' clinic"), findsOne);
      expect(find.text('This class'), findsNothing);
      expect(
        find.text(
          'For another time, place or price, cancel the class and make a new '
          'one. Your students join it from its link.',
        ),
        findsOne,
      );
      await typeIn(t, 'Title', ' Serve clinic ');
      await tapText(t, 'Save');
      expect(sentBody(app, 'PATCH', '$classesPath/$classId/words'), {
        'scope': 'this_class',
        // Not the description: another phone may have changed it since.
        'title': 'Serve clinic',
      });
      expect(find.text('Save'), findsNothing);
      expect(find.text('Serve clinic'), findsOneWidget);
    });

    testPhone('a weekly class asks which classes the new title is for', (
      t,
    ) async {
      const refused =
          "This class is over or was cancelled, so it can't be changed now.";
      final weekly = weeklyExample();
      (weekly['group_class'] as Map<String, dynamic>)
        ..['title'] = 'Tennis group class'
        ..['edit_choices'] = [
          {'scope': 'this_class', 'label': 'Just this class (Wed 16 Dec)'},
          {'scope': 'all_later', 'label': 'This and all future classes'},
        ];
      final app = await open(
        t,
        classApp(
          details: weekly,
          reply: (o) => o.method == 'PATCH'
              ? jsonReply(409, {
                  'error': {'code': 'class_over', 'message': refused},
                })
              : null,
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Edit title and description');
      expect(
        find.text('Leave it empty for "Tennis group class".'),
        findsOneWidget,
      );
      await tapText(t, 'This and all future classes');
      await tapText(t, 'Save');
      final body = sentBody(app, 'PATCH', '$classesPath/$classId/words');
      expect((body['scope'], body['title']), ('all_later', ''));
      // The refusal shows in the sheet, which keeps what was typed.
      expect(find.text(refused), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
    });

    testPhone('a weekly class gets another price from a date', (t) async {
      final weekly = changeableClass();
      final app = await open(
        t,
        classApp(
          details: weekly,
          reply: (o) => o.method == 'PATCH' ? jsonReply(200, weekly) : null,
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Edit title and description');
      expect(
        find.text(
          'For another price or place, use "Change price or place". For '
          'another time, cancel the class and make a new one. Your students '
          'join it from its link.',
        ),
        findsOneWidget,
      );
      await t.tapAt(const Offset(10, 10));
      await t.pumpAndSettle();
      await tapText(t, 'Change price or place');
      await typeIn(t, '2 students', '');
      await tapText(t, 'Save and tell students');
      expect(find.text('Type a rate for every class size.'), findsOneWidget);
      await typeIn(t, '2 students', '70');
      await tapText(t, 'Save and tell students');
      expect(sentBody(app, 'PATCH', '$classesPath/$classId/terms'), {
        'rates': [
          {'students': 2, 'hourly_rate_cents': 7000},
        ],
        'location_name': 'Kallang Tennis Centre',
        'location_detail': 'Court 3',
        'starts_on': '2026-12-27',
        // Not the place: another phone may have changed it since.
        'changed': ['rates'],
      });
      expect(find.text('Save and tell students'), findsNothing);
    });

    testPhone('another place from another day says that both changed', (
      t,
    ) async {
      final app = await open(
        t,
        classApp(
          details: changeableClass(),
          reply: (o) =>
              o.method == 'PATCH' ? jsonReply(200, changeableClass()) : null,
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Change price or place');
      await typeIn(t, 'Place', 'Yio Chu Kang courts');
      await tapText(t, 'Sun 27 Dec');
      await t.tap(find.text('30'));
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      final save = find.text('Save and tell students');
      await t.ensureVisible(save);
      await t.pumpAndSettle();
      final button = t.getCenter(save);
      final answer = Completer<void>();
      app.adapter.hold = answer.future;
      await t.tapAt(button);
      await t.pump();
      await t.tapAt(button);
      await t.pump();
      app.adapter.hold = null;
      answer.complete();
      await t.pumpAndSettle();
      // Two taps, sent once.
      expect(sentBody(app, 'PATCH', '$classesPath/$classId/terms'), {
        'rates': <Object>[],
        'location_name': 'Yio Chu Kang courts',
        'location_detail': 'Court 3',
        'starts_on': '2026-12-30',
        'changed': ['place', 'starts_on'],
      });
    });

    testPhone('a change planned before is said, and its day kept', (t) async {
      const line =
          r'From Wed 13 Jan each student pays S$105 with 2 in the class, S$75 '
          r'with 3 or S$82.50 with 4. Until then each student pays S$90 with 2 '
          r'in the class, S$75 with 3 or S$82.50 with 4.';
      // The boxes start from the change planned, not from today's rates.
      final [two, ...others] =
          (classExample()['group_class'] as Map<String, dynamic>)['rates']
              as List<dynamic>;
      final app = await open(
        t,
        classApp(
          details: changeableClass(
            planned: {
              'rates': [
                {
                  ...two as Map<String, dynamic>,
                  'hourly_rate_cents': 7000,
                  'hourly_rate': r'S$70',
                  'price_cents': 10500,
                  'price': r'S$105',
                },
                ...others,
              ],
              'starts_on': '2027-01-13',
              'line': line,
            },
          ),
          reply: (o) => o.method == 'PATCH' ? errorReply(409, 'planned') : null,
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Change price or place');
      expect(find.text(line), findsOneWidget);
      expect(boxText(t, '2 students'), '70');
      await typeIn(t, '3 students', '65');
      await tapText(t, 'Save and tell students');
      final body = sentBody(app, 'PATCH', '$classesPath/$classId/terms');
      expect(body['starts_on'], '2027-01-13');
      // Refused: said on the sheet, and the class behind it is read again.
      expect(find.text('test message for planned'), findsOneWidget);
      expect(find.text('Save and tell students'), findsOneWidget);
      expect(app.requestsTo('GET', '$classesPath/$classId'), hasLength(2));
    });

    testPhone('after a lost answer the next Save sends the whole change', (
      t,
    ) async {
      final app = await open(
        t,
        classApp(
          details: changeableClass(),
          reply: (o) => o.method == 'PATCH' ? noAnswer(o) : null,
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Change price or place');
      await typeIn(t, '2 students', '70');
      await tapText(t, 'Save and tell students');
      // Back to the old rate: the first press may have saved the new one.
      await typeIn(t, '2 students', '60');
      await tapText(t, 'Save and tell students');
      final body =
          app.requestsTo('PATCH', '$classesPath/$classId/terms').last.data
              as Map;
      expect(body.containsKey('changed'), isFalse);
      expect(body['rates'], [
        {'students': 2, 'hourly_rate_cents': 6000},
        {'students': 3, 'hourly_rate_cents': 5000},
        {'students': 4, 'hourly_rate_cents': 5500},
      ]);
    });

    testPhone('new words refused as the class is cancelled: the page behind '
        'says so too', (t) async {
      var refused = false;
      await open(
        t,
        classApp(
          reply: (o) {
            if (o.method == 'PATCH') {
              refused = true;
              return errorReply(409, 'class_over');
            }
            return refused && o.path == '$classesPath/$classId'
                ? jsonReply(
                    200,
                    cancelledAnswer('')
                      ..['group_class']['edit_choices'] = <Object>[],
                  )
                : null;
          },
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Edit title and description');
      await typeIn(t, 'What the class covers', 'Volleys.');
      await tapText(t, 'Save');
      expect(find.text('test message for class_over'), findsOneWidget);
      await tapText(t, 'Go back');
      await tapText(t, 'Leave');
      expect(find.text(youCancelled), findsOneWidget);
      expect(find.text('Cancel class'), findsNothing);
      expect(find.text('Edit title and description'), findsNothing);
    });

    testPhone('a one-off class has no other price or place', (t) async {
      await open(t, classApp(), Routes.groupClass(classId));
      expect(find.text('0 of 4 joined'), findsOneWidget);
      expect(find.text('Change price or place'), findsNothing);
    });

    testPhone('a class that is over keeps its title', (t) async {
      final over = classExample();
      (over['group_class'] as Map<String, dynamic>)['edit_choices'] =
          <Map<String, dynamic>>[];
      await open(t, classApp(details: over), Routes.groupClass(classId));
      expect(find.text('0 of 4 joined'), findsOneWidget);
      expect(find.text('Edit title and description'), findsNothing);
    });

    testPhone('lets anyone find the class, or only people with the link', (
      t,
    ) async {
      final app = await open(
        t,
        classApp(
          reply: (o) {
            if (o.method != 'PATCH') return null;
            return jsonReply(200, listed());
          },
        ),
        Routes.groupClass(classId),
      );
      final readAgain = await holdPages(t, app);
      await tapText(t, 'Anyone');
      expect(sentBody(app, 'PATCH', '$classesPath/$classId'), {'listed': true});
      expect(find.text('The class is on your booking page.'), findsOneWidget);
      expect(readAgain(), ['home', 'schedule', 'requests']);
      expect(find.textContaining('Nobody sees who is in it.'), findsOneWidget);
    });

    testPhone('hides the class from the students the coach picks', (t) async {
      final students = [
        {
          'learner_id': 'l1',
          'learner_name': 'Chloe',
          'learner_age': '9 this year',
          'payer_name': 'Lisa Moh',
          'hidden': false,
          'why_not': null,
        },
        {
          'learner_id': 'l2',
          'learner_name': 'Marcus Tan',
          'learner_age': null,
          'payer_name': null,
          'hidden': false,
          'why_not': 'Has a place in it',
        },
        {
          'learner_id': 'l3',
          'learner_name': 'Nina Park',
          'learner_age': null,
          'payer_name': null,
          'hidden': true,
          'why_not': null,
        },
      ];
      final app = await open(
        t,
        classApp(
          reply: (o) {
            if (!o.path.endsWith('/hiding')) return null;
            if (o.method == 'GET') {
              return jsonReply(200, {'students': students});
            }
            final j = classExample();
            (j['group_class'] as Map<String, dynamic>)['hidden_from'] = [
              'Chloe',
              'Nina Park',
            ];
            return jsonReply(200, j);
          },
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Hide from students');
      expect(find.text('Hide this class from'), findsOneWidget);
      // Someone in the class can't be picked.
      await tapText(t, 'Marcus Tan · Has a place in it');
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
            .enabled,
        isFalse,
      );
      await tapText(t, 'Chloe, 9 this year · Lisa Moh pays');
      await tapText(t, 'Save');
      expect(sentBody(app, 'PUT', '$classesPath/$classId/hiding'), {
        'learner_ids': ['l1', 'l3'],
        'changed': ['l1'],
      });
      expect(find.text('Hidden from Chloe, Nina Park.'), findsOneWidget);
    });

    testPhone('what cancelling a weekly class does has changed: the sheet '
        'opens again on the classes picked and says so', (t) async {
      final details = weeklyExample();
      (details['group_class'] as Map<String, dynamic>)['cancel_choices'] = [
        {
          'scope': 'this_class',
          'label': 'Just this class (Wed 16 Dec)',
          'reasons': [
            {...cantMakeIt, 'penalty_line': lateLine, 'shown': '1-1'},
          ],
        },
        {
          'scope': 'all_later',
          'label': 'This and all future classes',
          'reasons': [
            {...cantMakeIt, 'penalty_line': laterLine, 'shown': '4-1'},
          ],
        },
      ];
      final app = await open(
        t,
        classApp(
          details: details,
          reply: (o) =>
              o.method == 'POST' ? errorReply(409, 'shown_changed') : null,
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Cancel class');
      await tapText(t, 'This and all future classes');
      // The penalty of the classes picked, not of this one alone.
      expect(find.text(laterLine), findsOneWidget);
      expect(find.text(lateLine), findsNothing);
      await tapText(t, 'Cancel classes');
      expect(
        sentBody(app, 'POST', '$classesPath/$classId/cancel')['shown'],
        '4-1',
      );
      expect(find.text('test message for shown_changed'), findsOneWidget);
      expect(
        find.text("Beginners' clinic · This and all future classes"),
        findsOneWidget,
      );
    });

    testPhone("what cancelling does has changed and the class can't be read: "
        'the refusal is still said', (t) async {
      var refused = false;
      await open(
        t,
        classApp(
          details: classWithStudents(),
          reply: (o) {
            if (o.method == 'POST') {
              refused = true;
              return errorReply(409, 'shown_changed');
            }
            return refused && o.path == '$classesPath/$classId'
                ? errorReply(404, 'not_found')
                : null;
          },
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Cancel class');
      await t.tap(find.widgetWithText(OutlinedButton, 'Cancel class').last);
      await t.pumpAndSettle();
      expect(find.text('test message for shown_changed'), findsOneWidget);
    });

    testPhone('while a change is being sent, nothing else can be pressed', (
      t,
    ) async {
      final app = await open(
        t,
        classApp(
          reply: (o) => o.method == 'PATCH' ? jsonReply(200, listed()) : null,
        ),
        Routes.groupClass(classId),
      );
      await t.ensureVisible(find.text('Cancel class'));
      await t.pumpAndSettle();
      final answer = slow(app);
      await t.tap(find.text('Anyone'));
      await t.pump();
      await t.tap(find.text('Anyone'));
      await t.tap(find.text('Cancel class'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Cancel this class?'), findsNothing);
      expect(enabled(t, 'Cancel class'), isFalse);
      expect(enabled(t, 'Hide from students'), isFalse);
      answer();
      await t.pumpAndSettle();
      expect(app.requestsTo('PATCH', '$classesPath/$classId'), hasLength(1));
      expect(enabled(t, 'Cancel class'), isTrue);
    });

    testPhone('takes the class off the booking page again', (t) async {
      final app = await open(
        t,
        classApp(
          details: listed(),
          reply: (o) =>
              o.method == 'PATCH' ? jsonReply(200, classExample()) : null,
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Only people with the link');
      expect(sentBody(app, 'PATCH', '$classesPath/$classId'), {
        'listed': false,
      });
      expect(
        find.text('Only people with the link can find the class.'),
        findsOneWidget,
      );
    });

    testPhone("of two who cancelled late, each answer is that student's", (
      t,
    ) async {
      // Two are left, so with both of these 4 count.
      Map<String, Object> late(String id, String name) {
        final first = name.split(' ').first;
        return {
          ...lateCancel,
          'id': id,
          'learner_name': name,
          'line': '$first cancelled late and pays S\$55.',
          'answer_by_line':
              "Choose before Wed 16 Dec, 8:00 am. If you don't, $first still "
              "counts. You can't change your answer afterwards.",
          'choices': [
            {'counts': true, 'label': 'S\$55 each, as if $first came'},
            {'counts': false, 'label': r'S$50 each, the rate for 3'},
          ],
          'shown': '2-5500-5000',
        };
      }

      final marcus = late('place-2', 'Marcus Tan');
      final details = classExample();
      (details['group_class'] as Map<String, dynamic>)['late_cancels'] = [
        late('place-1', 'Priya Lim'),
        marcus,
      ];
      final app = await open(
        t,
        classApp(
          details: details,
          reply: (o) => o.method == 'POST' ? jsonReply(200, details) : null,
        ),
        Routes.groupClass(classId),
      );
      // Until when, and what no answer means.
      expect(find.text(marcus['answer_by_line']! as String), findsOneWidget);
      final his = find.bySemanticsLabel(
        r'S$50 each, the rate for 3, Marcus Tan',
      );
      await t.ensureVisible(his);
      await t.pumpAndSettle();
      final answer = slow(app);
      await t.tap(his);
      await t.pump();
      expect(find.text('Sending…'), findsOneWidget);
      answer();
      await t.pumpAndSettle();
      expect(
        sentBody(app, 'POST', '$classesPath/$classId/late_cancels/place-2'),
        {'counts': false, 'shown': '2-5500-5000'},
      );
    });

    testPhone('the share sheet a new class opens with stays closed after a '
        'change', (t) async {
      await open(
        t,
        classApp(
          reply: (o) => o.method == 'PATCH' ? jsonReply(200, listed()) : null,
        ),
        Routes.groupClassShare(classId),
      );
      await tapText(t, 'Done');
      await tapText(t, 'Anyone');
      expect(find.text('The class is on your booking page.'), findsOneWidget);
      expect(find.text('Copy'), findsNothing);
    });

    testPhone('only the new description is sent, and only once', (t) async {
      final app = await open(
        t,
        classApp(
          reply: (o) =>
              o.method == 'PATCH' ? jsonReply(200, classExample()) : null,
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Edit title and description');
      // What it says now is there to change, not to type again.
      expect(
        boxText(t, 'What the class covers'),
        'Grips, rallying and serving.',
      );
      await typeIn(t, 'What the class covers', 'Volleys.');
      final save = find.widgetWithText(FilledButton, 'Save');
      await t.ensureVisible(save);
      await t.pumpAndSettle();
      final button = t.getCenter(save);
      final answer = slow(app);
      await t.tapAt(button);
      await t.pump();
      await t.tapAt(button);
      await t.pump();
      answer();
      await t.pumpAndSettle();
      expect(sentBody(app, 'PATCH', '$classesPath/$classId/words'), {
        'scope': 'this_class',
        'description': 'Volleys.',
      });
    });

    testPhone('a description that was cleared is sent empty, for just this '
        'class unless another is picked', (t) async {
      final weekly = weeklyExample();
      (weekly['group_class'] as Map<String, dynamic>)['edit_choices'] = [
        {'scope': 'this_class', 'label': 'Just this class (Wed 16 Dec)'},
        {'scope': 'all_later', 'label': 'This and all future classes'},
      ];
      final app = await open(
        t,
        classApp(
          details: weekly,
          reply: (o) => o.method == 'PATCH' ? jsonReply(200, weekly) : null,
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Edit title and description');
      await typeIn(t, 'What the class covers', '');
      await tapText(t, 'Save');
      expect(sentBody(app, 'PATCH', '$classesPath/$classId/words'), {
        'scope': 'this_class',
        'description': '',
      });
    });

    testPhone('shows the class again to a student it was hidden from', (
      t,
    ) async {
      var fails = true;
      final app = await open(
        t,
        classApp(
          details: weeklyExample(),
          reply: (o) {
            if (!o.path.endsWith('/hiding')) return null;
            if (o.method == 'PUT') return jsonReply(200, weeklyExample());
            if (fails) return errorReply(500, 'server_error');
            return jsonReply(200, {
              'students': [
                {
                  'learner_id': 'l1',
                  'learner_name': 'Nina Park',
                  'learner_age': null,
                  'payer_name': null,
                  'hidden': true,
                  // They got a place some other way since.
                  'why_not': 'Has a place in it',
                },
              ],
            });
          },
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Hide from students');
      expect(find.textContaining('It counts for every week.'), findsOneWidget);
      // The students didn't load the first time.
      expect(find.text('test message for server_error'), findsOneWidget);
      fails = false;
      await tapText(t, 'Try again');
      await tapText(t, 'Nina Park');
      await tapText(t, 'Save');
      expect(sentBody(app, 'PUT', '$classesPath/$classId/hiding'), {
        'learner_ids': <String>[],
        'changed': ['l1'],
      });
      expect(find.text('Saved.'), findsOneWidget);
    });

    testPhone('shows who is on the waiting list, first in line first', (
      t,
    ) async {
      const line =
          'When a place opens, the first in line gets it, until 2 hours '
          'before the class.';
      final details = classExample();
      (details['group_class'] as Map<String, dynamic>)
        ..['waiting_list'] = [
          {
            'learner_name': 'Nina Park',
            'learner_age': null,
            'payer_name': null,
            'way_line': 'Joins automatically',
          },
          {
            'learner_name': 'Chloe',
            'learner_age': '9 this year',
            'payer_name': 'Lisa Moh',
          },
        ]
        ..['waiting_line'] = line;
      await open(t, classApp(details: details), Routes.groupClass(classId));
      await t.ensureVisible(find.text(line));
      await t.pumpAndSettle();
      expect(find.text('Waiting list'), findsOneWidget);
      expect(
        t.getTopLeft(find.text('Nina Park')).dy,
        lessThan(t.getTopLeft(find.text('Chloe, 9 this year')).dy),
      );
      expect(find.text('Joins automatically'), findsOneWidget);
    });

    testPhone('shows the forecast and the rain check', (t) async {
      const forecast = "NEA's forecast: thundery showers";
      const check = 'No rain near Kallang Tennis Centre as of 7:15 am';
      final details = classExample();
      (details['group_class'] as Map<String, dynamic>)['rain'] = {
        'forecast': 'Thundery showers',
        'line': forecast,
        'card_line': 'Thundery showers · no rain as of 7:15 am',
        'check': {'rained': false, 'line': check, 'ask': null},
      };
      await open(t, classApp(details: details), Routes.groupClass(classId));
      expect(find.text(forecast), findsOneWidget);
      expect(find.text(check), findsOneWidget);
      expect(find.text('Weather data: NEA'), findsOneWidget);
    });

    testPhone('reports the time weather stopped the class', (t) async {
      final details = classExample();
      (details['group_class'] as Map<String, dynamic>)['can_report_weather'] =
          true;
      var fail = true;
      final reported = classExample();
      (reported['group_class'] as Map<String, dynamic>)['weather_line'] =
          stoppedLine;
      final app = await open(
        t,
        classApp(
          details: details,
          reply: (o) => switch (o.path.split('/').last) {
            'weather_options' when fail => errorReply(500, 'server_error'),
            'weather_options' => jsonReply(
              200,
              readExample('coach_group_class_weather_options')
                  as Map<String, dynamic>,
            ),
            'weather_report' => jsonReply(201, reported),
            _ => null,
          },
        ),
        Routes.groupClass(classId),
      );
      await tapText(t, 'Weather stop');
      expect(find.text('When did weather stop play?'), findsOneWidget);
      // The times didn't load the first time.
      expect(find.text('8:20 am'), findsNothing);
      fail = false;
      await tapText(t, 'Try again');
      expect(
        find.text('Time played rounds up to the next 15 minutes.'),
        findsOneWidget,
      );
      await tapText(t, '8:20 am');
      expect(find.text('No credit is given for the rest.'), findsOneWidget);
      await tapText(t, 'Weather stop at 8:20 am');
      expect(sentBody(app, 'POST', '$classesPath/$classId/weather_report'), {
        'stopped_at': '2026-12-16T08:20:00+08:00',
      });
      expect(
        find.text('Weather reported. The students are told.'),
        findsOneWidget,
      );
      expect(find.text(stoppedLine), findsOneWidget);
      expect(find.text('Weather stop'), findsNothing);
    });
  });
}
