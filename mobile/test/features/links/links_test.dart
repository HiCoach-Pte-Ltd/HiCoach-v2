import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/widgets/refusal.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/core/widgets/avatar.dart';
import 'package:hi_coach/core/widgets/hc_text_field.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:hi_coach/core/widgets/segmented_control.dart';
import 'package:hi_coach/core/widgets/typed_text.dart';
import 'package:hi_coach/features/links/link_models.dart';
import 'package:hi_coach/features/links/link_times.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart' show readExample;
import '../../support/slow_answer.dart' show goTo, slow;
import '../lesson/lesson_support.dart';

/// Records what the app asked to copy, open or share.
class FakeSharing implements Sharing {
  FakeSharing({this.opens = true, this.copies = true});

  final bool opens;

  /// False: the browser refuses to copy.
  final bool copies;
  final copied = <String>[];
  final opened = <Uri>[];
  final shared = <String>[];

  /// Where an iPad was told to point each share sheet.
  final from = <Rect>[];

  /// The names of the files given to the person, with their contents.
  final saved = <String, List<int>>{};

  @override
  Future<void> copy(String text) async =>
      copies ? copied.add(text) : throw Exception('Clipboard.setData failed.');

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return opens;
  }

  @override
  Future<void> share(
    String text, {
    required Rect origin,
    String? subject,
  }) async {
    shared.add(text);
    from.add(origin);
  }

  @override
  Future<void> saveFile(
    List<int> bytes, {
    required String name,
    required String type,
    required Object origin,
  }) async => saved[name] = bytes;
}

class FakeContacts implements ContactsPicker {
  FakeContacts(this.contacts);

  final List<PickedContact> contacts;

  @override
  bool get available => true;

  @override
  Future<List<PickedContact>> pick() async => contacts;
}

const lessonId = 'e769b1b0-38b3-5c6a-81a2-fb6e9e7d4885';

const linkJson = {
  'url': 'https://hicoach.app/l/K7QM4-XP2RD',
  'shown': 'hicoach.app/l/K7QM4-XP2RD',
  'code': 'K7QM4-XP2RD',
  'heading': "Chloe's serve with Daniel Reyes",
  'message':
      "Hi Lisa, here's Chloe's next lesson with me: Sun 13 Dec, 9:00 am at "
      'Condo court. Check the details and accept here: '
      'hicoach.app/l/K7QM4-XP2RD',
};

Map<String, dynamic> lessonWithLink() {
  final j = deepCopy(readExample('coach_lesson')) as Map<String, dynamic>;
  j['link'] = {
    ...linkJson,
    'waiting_line': 'Waiting for Lisa Moh to accept',
    'lines': [
      'Others can still book this time until Lisa accepts.',
      "The link closes if Lisa hasn't accepted by the end of the lesson.",
    ],
  };
  return j;
}

const studentsJson = {
  'students': [
    {
      'learner_id': 'l1',
      'payer_id': 'p1',
      'name': 'Lisa Moh',
      'learner_name': 'Chloe',
      'learner_age': '9 this year',
      'line': 'Parent of Chloe',
      'for_child': true,
    },
  ],
};

Map<String, dynamic> checkJson({Map<String, dynamic>? refusal}) => {
  'refusal': refusal,
  'warnings': ['Outside your weekly hours.'],
  'price': r'S$80',
  'price_line': 'No distance charge.',
  'hourly_rate_cents': 8000,
  'usual_hourly_rate_cents': 8000,
};

Map<String, dynamic> inviteJson({bool sent = false}) => {
  'booking_page': {
    'slug': 'daniel-reyes',
    'url': 'https://hicoach.app/daniel-reyes',
    'shown': 'hicoach.app/daniel-reyes',
    'message':
        'Hi, you can now book lessons with me on HiCoach. Pick a time '
        'here: hicoach.app/daniel-reyes',
  },
  'students': [
    {
      'id': 's1',
      'name': 'Marcus Tan',
      'mobile': '+6591234567',
      'sent': sent,
      'message':
          'Hi Marcus, you can now book lessons with me on HiCoach. Pick a '
          'time here: hicoach.app/daniel-reyes',
      'whatsapp_url': 'https://wa.me/6591234567?text=Hi%20Marcus',
    },
  ],
  'sent_count': sent ? 1 : 0,
};

/// The ids of the coach's two sports in docs/api/examples/coach_sports.json.
const tennisId = '1b0e6a52-7d4c-4e21-a7a5-3f2d9c8b6e10';
const pickleballId = '5c3e8f10-2a4b-4c6d-9e8f-0a1b2c3d4e20';

/// What a coach teaches: Tennis at S$80 an hour and, with [two], Pickleball
/// at [pickleballRate] (null while it has no rate).
Map<String, dynamic> sportsJson({bool two = false, int? pickleballRate}) {
  final j = deepCopy(readExample('coach_sports')) as Map<String, dynamic>;
  final sports = j['sports'] as List<dynamic>;
  (sports[1] as Map<String, dynamic>)['hourly_rate_cents'] = pickleballRate;
  if (!two) sports.removeLast();
  return j;
}

/// Answers as the API does for a coach of Tennis and Pickleball: a call
/// about a lesson or a class needs `sport_id`, and a sport with no rate yet
/// is refused. Null for every other call.
ResponseBody? twoSportsReply(RequestOptions o, {int? pickleballRate = 6000}) {
  if (o.path == '/api/v1/coach/sports') {
    return jsonReply(
      200,
      sportsJson(two: true, pickleballRate: pickleballRate),
    );
  }
  final given = o.method == 'GET' ? o.queryParameters : o.data;
  final needsSport =
      o.path.contains('/coach/lesson_links') ||
      o.path.contains('/coach/group_classes');
  if (!needsSport || given is! Map) return null;
  final sport = given['sport_id'];
  if (sport != tennisId && sport != pickleballId) {
    return jsonReply(422, {
      'error': {
        'code': 'link_sport',
        'message': 'Pick one of the sports you teach.',
      },
    });
  }
  if (sport == pickleballId && pickleballRate == null) {
    return jsonReply(409, {
      'error': {'code': 'rate_needed', 'message': rateNeeded},
    });
  }
  if (o.path.endsWith('/lesson_links/check')) {
    final usual = sport == tennisId ? 8000 : pickleballRate!;
    return jsonReply(200, {...checkJson(), 'usual_hourly_rate_cents': usual});
  }
  return null;
}

const checkPath = '/api/v1/coach/lesson_links/check';
const rateLabel = r'Hourly rate (S$)';
const rateNeeded = 'Set your hourly rate for Pickleball first.';

/// Picks [choice] in the Sport dropdown on show.
Future<void> pickSport(WidgetTester t, String choice) async {
  final box = find.byType(DropdownButtonFormField<String>);
  await t.ensureVisible(box);
  await t.pumpAndSettle();
  await t.tap(box);
  await t.pumpAndSettle();
  await t.tap(find.text(choice).last);
  await t.pumpAndSettle();
}

String boxText(WidgetTester t, String label) =>
    t.widget<TextField>(field(label)).controller!.text;

/// The signed-in coach's app, answering New lesson's and Invite's calls from
/// [reply] first and everything else as on the lesson screen.
TestApp linksApp({
  FutureOr<ResponseBody>? Function(RequestOptions)? reply,
  Map<String, dynamic>? lesson,
  List<Override> overrides = const [],
  DateTime? now,
}) {
  final base = lessonApp(lesson ?? lessonWithLink()).adapter.reply;
  return TestApp(
    token: 'tok',
    now: now ?? saturdayMorning,
    overrides: overrides,
    reply: (o) {
      final own = reply?.call(o);
      if (own != null) return own;
      return switch ((o.method, o.path)) {
        ('GET', '/api/v1/coach/sports') => jsonReply(200, sportsJson()),
        ('GET', '/api/v1/coach/students') ||
        (
          'POST',
          '/api/v1/coach/students/search',
        ) => jsonReply(200, studentsJson),
        ('GET', '/api/v1/coach/lesson_links/check') => jsonReply(
          200,
          checkJson(),
        ),
        ('GET', '/api/v1/coach/invited_students') => jsonReply(
          200,
          inviteJson(),
        ),
        ('GET', priceAdvicePath) => jsonReply(200, priceAdviceJson),
        _ => base(o),
      };
    },
  );
}

Future<TestApp> open(WidgetTester t, TestApp app, String route) async {
  await app.pump(t);
  app.container.read(routerProvider).push(route);
  await t.pumpAndSettle();
  return app;
}

/// The box called [label]; "2 students" is what each of 2 students pays.
Finder field(String label) => find.descendant(
  of: find.byWidgetPredicate(
    (w) =>
        w is HcTextField &&
        const [
          '',
          ', each student',
        ].any((more) => (w.spoken ?? w.label) == '$label$more'),
  ),
  matching: find.byType(TextField),
);

Future<void> tapText(WidgetTester t, String text) async {
  await t.ensureVisible(find.text(text).first);
  await t.pumpAndSettle();
  await t.tap(find.text(text).first);
  await t.pumpAndSettle();
}

Future<void> typeIn(WidgetTester t, String label, String text) async {
  await t.ensureVisible(field(label));
  await t.enterText(field(label), text);
  await t.pump();
}

bool enabled(WidgetTester t, String label) => t
    .widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    )
    .enabled;

Map<String, dynamic> sentBody(TestApp app, String method, String path) =>
    app.requestsTo(method, path).single.data as Map<String, dynamic>;

void main() {
  group('the New lesson button', () {
    testPhone('is at the top of Home and opens New lesson', (t) async {
      final app = linksApp();
      await app.pump(t);
      expect(find.text('Morning, Daniel'), findsOneWidget);
      await t.tap(find.widgetWithText(FilledButton, 'New lesson'));
      await t.pumpAndSettle();
      expect(find.text('Send a lesson link'), findsOneWidget);
    });

    testPhone('is at the top of Schedule too; Back goes back to Schedule', (
      t,
    ) async {
      final app = linksApp();
      await app.pump(t);
      await t.tap(find.text('Schedule'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'New lesson'));
      await t.pumpAndSettle();
      expect(find.text('Send a lesson link'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text('Schedule'), findsNWidgets(2)); // title and tab
    });

    testWidgets('covers nothing on a small phone, and the whole of Schedule\'s '
        'top shows', (t) async {
      t.view.physicalSize = const Size(320, 568);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final app = linksApp();
      await app.pump(t);
      expect(find.byType(FloatingActionButton), findsNothing);
      await t.tap(find.text('Schedule'));
      await t.pumpAndSettle();
      expect(find.byType(FloatingActionButton), findsNothing);
      final button = t.getRect(find.widgetWithText(FilledButton, 'New lesson'));
      final filters = t.getRect(find.byType(HcSegmentedControl).last);
      expect(filters.top, greaterThan(button.bottom));
      // The dark top stands whole over the list: it is in nothing that scrolls.
      expect(
        Scrollable.maybeOf(t.element(find.byType(HcSegmentedControl).last)),
        isNull,
      );
      expect(
        find.byType(HcSegmentedControl).last.hitTestable(),
        findsOneWidget,
      );
    });
  });

  group('New lesson', () {
    testPhone("starts at the coach's next free time", (t) async {
      final app = await open(
        t,
        linksApp(
          reply: (o) => o.path == '/api/v1/coach/lesson_links/next_free'
              ? jsonReply(200, {'starts_at': '2026-12-14T17:00:00+08:00'})
              : null,
        ),
        Routes.lessonLink,
      );
      expect(find.text('Mon 14 Dec'), findsOneWidget);
      expect(find.text('5:00 to 6:00 pm'), findsOneWidget);
      expect(
        app
            .requestsTo('GET', '/api/v1/coach/lesson_links/next_free')
            .single
            .queryParameters,
        {'duration_minutes': '60'},
      );
      expect(
        app.requestsTo('GET', checkPath).last.queryParameters['starts_at'],
        '2026-12-14T17:00:00+08:00',
      );
    });

    testPhone('flipping Repeats before the free time comes still moves it', (
      t,
    ) async {
      final app = linksApp(
        reply: (o) => o.path == '/api/v1/coach/lesson_links/next_free'
            ? jsonReply(200, {'starts_at': '2026-12-14T17:00:00+08:00'})
            : null,
      );
      await app.pump(t);
      final gate = Completer<void>();
      app.adapter.hold = gate.future;
      app.container.read(routerProvider).push(Routes.lessonLink);
      // The replies are held, so a spinner keeps the frames going.
      await t.pump(const Duration(milliseconds: 500));
      await t.pump(const Duration(milliseconds: 500));
      await t.ensureVisible(find.text('Repeats'));
      await t.tap(find.text('Repeats'));
      await t.pump();
      app.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('Mon 14 Dec'), findsOneWidget);
      expect(find.text('5:00 to 6:00 pm'), findsOneWidget);
    });

    testPhone('with no free time it starts at 9:00 am tomorrow', (t) async {
      await open(
        t,
        linksApp(
          reply: (o) => o.path == '/api/v1/coach/lesson_links/next_free'
              ? jsonReply(200, {'starts_at': null})
              : null,
        ),
        Routes.lessonLink,
      );
      expect(find.text('Sun 13 Dec'), findsOneWidget);
      expect(find.text('9:00 to 10:00 am'), findsOneWidget);
    });

    testPhone('a price that has changed since is shown, and one more press '
        'sends the lesson', (t) async {
      var dollars = 80;
      final app = await open(
        t,
        linksApp(
          reply: (o) {
            if (o.path == checkPath) {
              return jsonReply(200, {
                ...checkJson(),
                'price': 'S\$$dollars',
                'hourly_rate_cents': dollars * 100,
                'usual_hourly_rate_cents': dollars * 100,
                'shown': '${dollars}00',
              });
            }
            if (o.method != 'POST') return null;
            if ((o.data as Map)['shown'] == '12000') {
              return jsonReply(201, {'lesson_id': lessonId, 'link': linkJson});
            }
            dollars = 120;
            return errorReply(409, 'shown_changed');
          },
        ),
        Routes.lessonLink,
      );
      await tapText(t, 'Lisa Moh');
      await typeIn(t, 'Place', 'Condo court');
      await tapText(t, 'Send lesson link');
      expect(find.text('test message for shown_changed'), findsOneWidget);
      expect(find.text(r'S$120'), findsOneWidget);
      await tapText(t, 'Send lesson link');
      expect(
        app
            .requestsTo('POST', '/api/v1/coach/lesson_links')
            .map((r) => (r.data as Map)['shown']),
        ['8000', '12000'],
      );
      expect(find.text('Message to Lisa'), findsOneWidget);
    });

    testPhone('a rate sent before its price has come goes without the old '
        'price', (t) async {
      final app = await open(
        t,
        linksApp(
          reply: (o) => switch ((o.method, o.path)) {
            (_, checkPath) => jsonReply(200, {...checkJson(), 'shown': '8000'}),
            ('POST', '/api/v1/coach/lesson_links') => jsonReply(201, {
              'lesson_id': lessonId,
              'link': linkJson,
            }),
            _ => null,
          },
        ),
        Routes.lessonLink,
      );
      await tapText(t, 'Lisa Moh');
      await typeIn(t, 'Place', 'Condo court');
      await typeIn(t, rateLabel, '95');
      await t.tap(find.text('Send lesson link'));
      await t.pumpAndSettle();
      final sent = sentBody(app, 'POST', '/api/v1/coach/lesson_links');
      expect(sent['hourly_rate_cents'], 9500);
      expect(sent, isNot(contains('shown')));
    });

    testPhone('the price of a rate typed over stays away', (t) async {
      final slow = Completer<ResponseBody>();
      await open(
        t,
        linksApp(
          reply: (o) {
            if (o.path != checkPath) return null;
            return switch (o.queryParameters['hourly_rate_cents']) {
              '9500' => slow.future,
              '9000' => jsonReply(200, {...checkJson(), 'price': r'S$90'}),
              _ => null,
            };
          },
        ),
        Routes.lessonLink,
      );
      for (final rate in ['95', '90']) {
        await typeIn(t, rateLabel, rate);
        await t.pump(const Duration(milliseconds: 500));
      }
      await t.pumpAndSettle();
      expect(find.text(r'S$90'), findsOneWidget);
      slow.complete(jsonReply(200, {...checkJson(), 'price': r'S$95'}));
      await t.pumpAndSettle();
      expect(find.text(r'S$90'), findsOneWidget);
      expect(find.text(r'S$95'), findsNothing);
    });

    testPhone('sends the link and opens Share the link', (t) async {
      final sharing = FakeSharing();
      final app = await open(
        t,
        linksApp(
          overrides: [sharingProvider.overrideWithValue(sharing)],
          reply: (o) => o.method == 'POST' && o.path.endsWith('lesson_links')
              ? jsonReply(201, {'lesson_id': lessonId, 'link': linkJson})
              : null,
        ),
        Routes.lessonLink,
      );
      expect(find.text('Send a lesson link'), findsOneWidget);
      expect(find.text('Sun 13 Dec'), findsOneWidget); // tomorrow
      expect(find.text('9:00 to 10:00 am'), findsOneWidget);
      expect(find.text(r'S$80'), findsOneWidget);
      expect(find.text('Outside your weekly hours.'), findsOneWidget);
      final check = app
          .requestsTo('GET', '/api/v1/coach/lesson_links/check')
          .last;
      expect(check.queryParameters, {
        'starts_at': '2026-12-13T09:00:00+08:00',
        'duration_minutes': '60',
        'repeats': 'false',
        'place_chosen_by': 'coach',
      });

      // Each student has their initial, as on Students (coach screens audit,
      // finding 16), and keeps it once picked.
      final face = find.widgetWithText(HcAvatar, 'L');
      expect(face, findsOneWidget);
      expect(find.byIcon(Symbols.person_rounded), findsNothing);
      await tapText(t, 'Lisa Moh');
      expect(face, findsOneWidget);
      expect(find.text('Parent of Chloe · 9 this year'), findsOneWidget);
      expect(find.text('Note for Lisa'), findsOneWidget);
      await typeIn(t, 'Place', 'Condo court');
      await typeIn(t, 'Title', "Chloe's serve");
      await typeIn(t, 'Note for Lisa', 'Bring water.');
      await typeIn(t, 'Your private note', 'Often late.');
      await tapText(t, 'Send lesson link');

      expect(sentBody(app, 'POST', '/api/v1/coach/lesson_links'), {
        'student': {'learner_id': 'l1', 'payer_id': 'p1'},
        'starts_at': '2026-12-13T09:00:00+08:00',
        'duration_minutes': 60,
        'repeats': false,
        'place_chosen_by': 'coach',
        'location_name': 'Condo court',
        'court_booker': 'student',
        'title': "Chloe's serve",
        'note_for_student': 'Bring water.',
        'private_note': 'Often late.',
      });
      // The lesson opens with "Share the link" up.
      expect(find.text("Chloe's serve with Daniel Reyes"), findsOneWidget);
      expect(find.text('Message to Lisa'), findsOneWidget);
      await t.tap(find.text('WhatsApp'));
      await t.pumpAndSettle();
      expect(sharing.opened.single.host, 'wa.me');
      expect(
        sharing.opened.single.queryParameters['text'],
        linkJson['message'],
      );
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      expect(find.text('Waiting for Lisa Moh to accept'), findsOneWidget);
    });

    testPhone('a link whose answer is lost is made once, and opens Share the '
        'link', (t) async {
      // Another link already waits at the same time: it isn't this one.
      final waiting = {
        ...(readExample('coach_schedule')! as Map)['lessons'][0] as Map,
        'id': 'older',
        'starts_at': '2026-12-13T09:00:00+08:00',
        'ends_at': '2026-12-13T10:00:00+08:00',
        'status': 'waiting_for_student',
      };
      var lessons = <Object?>[waiting];
      final app = await open(
        t,
        linksApp(
          reply: (o) {
            if (o.path == '/api/v1/coach/schedule' &&
                o.queryParameters['from'] == '2026-12-13') {
              return jsonReply(200, {
                ...readExample('coach_schedule')! as Map<String, dynamic>,
                'lessons': lessons,
              });
            }
            if (o.method == 'POST' && o.path.endsWith('lesson_links')) {
              lessons = [
                waiting,
                {...waiting, 'id': lessonId},
              ];
              return noAnswer(o);
            }
            return null;
          },
        ),
        Routes.lessonLink,
      );
      await tapText(t, 'Lisa Moh');
      await typeIn(t, 'Place', 'Condo court');
      await tapText(t, 'Send lesson link');
      expect(
        app.requestsTo('POST', '/api/v1/coach/lesson_links'),
        hasLength(1),
      );
      expect(find.text("Chloe's serve with Daniel Reyes"), findsOneWidget);
    });

    testPhone('a taken time shows why and the link cannot be sent', (t) async {
      await open(
        t,
        linksApp(
          reply: (o) => o.path.endsWith('/check')
              ? jsonReply(
                  200,
                  checkJson(
                    refusal: {
                      'code': 'time_taken',
                      'message': 'You already have a lesson then.',
                    },
                  ),
                )
              : null,
        ),
        Routes.lessonLink,
      );
      expect(find.text('You already have a lesson then.'), findsOneWidget);
      expect(enabled(t, 'Send lesson link'), isFalse);
    });

    group('book as confirmed', () {
      const offerJson = {
        'allowed': true,
        'button': 'Book as confirmed',
        'line':
            'Has Lisa already agreed to this lesson? Book it as confirmed and '
            "Lisa doesn't need to accept. It is paid with 1 h of Lisa's "
            'tennis credit.',
        'question': 'Book this lesson as confirmed?',
        'lines': [
          "Only do this if Lisa has agreed to it. Lisa isn't asked to accept.",
          "It is paid with 1 h of Lisa's tennis credit. No card is charged for the lesson.",
          'Lisa is told now and can cancel free for 24 hours. After that, '
              'your usual cancellation rules apply.',
        ],
        'heading': 'Send a lesson or book it as confirmed',
        'price_note':
            'If you send it, Lisa sees the price before accepting. If you '
            "book it as confirmed, it is paid with 1 h of Lisa's tennis "
            'credit.',
      };
      const notice =
          "Chloe's lesson on Sun 13 Dec, 9:00 am is booked. Lisa has been "
          'told and can cancel free until Sun 13 Dec, 8:45 am.';

      /// The check offers [confirm] once a student is asked about.
      ResponseBody? Function(RequestOptions) offering(
        Map<String, dynamic>? confirm, {
        ResponseBody? Function(RequestOptions)? post,
      }) => (o) {
        if (o.method == 'POST') return post?.call(o);
        if (!o.path.endsWith('/check')) return null;
        final asked = o.queryParameters.containsKey('student[payer_id]');
        return jsonReply(200, {
          ...checkJson(),
          'confirm': asked ? confirm : null,
        });
      };

      testPhone('is offered for the student picked, asks first, then books', (
        t,
      ) async {
        final app = await open(
          t,
          linksApp(
            reply: offering(
              offerJson,
              post: (o) => o.path == '/api/v1/coach/lessons'
                  ? jsonReply(201, {'lesson_id': lessonId, 'notice': notice})
                  : null,
            ),
          ),
          Routes.lessonLink,
        );
        expect(find.text('Book as confirmed'), findsNothing);

        await tapText(t, 'Lisa Moh');
        final check = app
            .requestsTo('GET', '/api/v1/coach/lesson_links/check')
            .last;
        expect(check.queryParameters['student[learner_id]'], 'l1');
        expect(check.queryParameters['student[payer_id]'], 'p1');
        expect(find.text(offerJson['line']! as String), findsOneWidget);
        // The heading and the price note speak of both ways, in the API's words.
        expect(find.text(offerJson['heading']! as String), findsOneWidget);
        expect(find.text('Send a lesson link'), findsNothing);
        expect(find.text(offerJson['price_note']! as String), findsOneWidget);
        expect(
          find.text('Lisa sees the price before accepting.'),
          findsNothing,
        );

        // The place is still asked for, and nothing is sent without it.
        await tapText(t, 'Book as confirmed');
        expect(
          find.text('Type the place, or leave it to the student.'),
          findsOneWidget,
        );
        await typeIn(t, 'Place', 'Condo court');
        expect(
          find.text('Type the place, or leave it to the student.'),
          findsNothing,
        );

        // "Not now" books nothing.
        await tapText(t, 'Book as confirmed');
        expect(find.text('Book this lesson as confirmed?'), findsOneWidget);
        for (final line in offerJson['lines']! as List<String>) {
          expect(find.text(line), findsOneWidget);
        }
        await tapText(t, 'Not now');
        expect(app.requestsTo('POST', '/api/v1/coach/lessons'), isEmpty);

        await tapText(t, 'Book as confirmed');
        await t.tap(find.widgetWithText(FilledButton, 'Book as confirmed'));
        await t.pumpAndSettle();
        expect(sentBody(app, 'POST', '/api/v1/coach/lessons'), {
          'student': {'learner_id': 'l1', 'payer_id': 'p1'},
          'starts_at': '2026-12-13T09:00:00+08:00',
          'duration_minutes': 60,
          'repeats': false,
          'place_chosen_by': 'coach',
          'location_name': 'Condo court',
          'court_booker': 'student',
          'title': '',
          'note_for_student': '',
          'private_note': '',
        });
        expect(app.requestsTo('POST', '/api/v1/coach/lesson_links'), isEmpty);
        // The lesson's screen opens, with what the student was told.
        expect(find.text(notice), findsOneWidget);
        expect(find.text('Send a lesson link'), findsNothing);
      });

      testPhone("can't be pressed while the lesson link is on its way", (
        t,
      ) async {
        final app = await open(
          t,
          linksApp(reply: offering(offerJson)),
          Routes.lessonLink,
        );
        await tapText(t, 'Lisa Moh');
        await typeIn(t, 'Place', 'Condo court');
        await t.pumpAndSettle();
        expect(enabled(t, 'Book as confirmed'), isTrue);
        final answer = slow(app);
        await t.tap(find.text('Send lesson link'));
        await t.pump();
        expect(find.text('Sending…'), findsOneWidget);
        expect(enabled(t, 'Book as confirmed'), isFalse);
        answer();
        await t.pumpAndSettle();
        expect(enabled(t, 'Book as confirmed'), isTrue);
      });

      testPhone('answered once the coach is on Students, the students are '
          'read again: the credit is less', (t) async {
        const overview = '/api/v1/coach/students/overview';
        final offer = offering(
          offerJson,
          post: (o) => o.path == '/api/v1/coach/lessons'
              ? jsonReply(201, {'lesson_id': lessonId, 'notice': notice})
              : null,
        );
        final app = await open(
          t,
          linksApp(
            reply: (o) => o.path == overview
                ? jsonReply(200, readExample('coach_students_overview'))
                : offer(o),
          ),
          Routes.lessonLink,
        );
        await tapText(t, 'Lisa Moh');
        await typeIn(t, 'Place', 'Condo court');
        await tapText(t, 'Book as confirmed');
        final gate = Completer<void>();
        app.adapter.hold = gate.future;
        await t.tap(find.widgetWithText(FilledButton, 'Book as confirmed'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
        // Students answers; the booking is still on its way.
        app.adapter.hold = null;
        await goTo(t, app, Routes.students);
        await t.pumpAndSettle();
        expect(app.requestsTo('GET', overview), hasLength(1));
        gate.complete();
        await t.pumpAndSettle();
        expect(find.text(notice), findsOneWidget);
        expect(app.requestsTo('GET', overview), hasLength(2));
      });

      testPhone('says why not, with no button, and goes when the student '
          'is changed', (t) async {
        const why =
            "Lisa has 30 min of tennis credit left, which doesn't cover this "
            'lesson. Send it as a lesson link.';
        await open(
          t,
          linksApp(reply: offering({'allowed': false, 'line': why})),
          Routes.lessonLink,
        );
        await tapText(t, 'Lisa Moh');
        expect(find.text(why), findsOneWidget);
        expect(find.text('Book as confirmed'), findsNothing);
        expect(enabled(t, 'Send lesson link'), isTrue);
        // Not offered: the form speaks of the lesson link only.
        expect(find.text('Send a lesson link'), findsOneWidget);
        expect(
          find.text('Lisa sees the price before accepting.'),
          findsOneWidget,
        );

        await tapText(t, 'Change');
        expect(find.text(why), findsNothing);
      });

      testPhone('a lesson that can only be sent still says the credit pays', (
        t,
      ) async {
        const note =
            "Lisa sees the price before accepting. It is paid with 1 h of "
            "Lisa's tennis credit.";
        await open(
          t,
          linksApp(
            reply: offering({
              'allowed': false,
              'line': 'Pick the place first.',
              'price_note': note,
            }),
          ),
          Routes.lessonLink,
        );
        await tapText(t, 'Lisa Moh');
        expect(find.text(note), findsOneWidget);
        expect(
          find.text('Lisa sees the price before accepting.'),
          findsNothing,
        );
        expect(find.text('Book as confirmed'), findsNothing);
      });

      testPhone('a refusal stays on the form with its sentence', (t) async {
        await open(
          t,
          linksApp(
            reply: offering(
              offerJson,
              post: (o) => errorReply(409, 'confirm_credit'),
            ),
          ),
          Routes.lessonLink,
        );
        await tapText(t, 'Lisa Moh');
        await typeIn(t, 'Place', 'Condo court');
        await tapText(t, 'Book as confirmed');
        await t.tap(find.widgetWithText(FilledButton, 'Book as confirmed'));
        await t.pumpAndSettle();
        expect(find.text('test message for confirm_credit'), findsOneWidget);
        expect(find.text(offerJson['heading']! as String), findsOneWidget);
      });

      for (final (button, path) in [
        ('Send lesson link', '/api/v1/coach/lesson_links'),
        ('Book as confirmed', '/api/v1/coach/lessons'),
      ]) {
        testPhone('$button: the weeks left out go back as shown, and when they '
            'have changed the form shows the new ones', (t) async {
          var weeks = 0;
          final app = await open(
            t,
            linksApp(
              reply: (o) {
                if (o.path == path) return errorReply(409, 'shown_changed');
                if (!o.path.endsWith('/check')) return null;
                weeks++;
                return jsonReply(200, {
                  ...checkJson(),
                  'warnings': ['Week $weeks is skipped.'],
                  'shown': 'weeks $weeks',
                  'confirm': offerJson,
                });
              },
            ),
            Routes.lessonLink,
          );
          await tapText(t, 'Lisa Moh');
          await typeIn(t, 'Place', 'Condo court');
          final had = weeks;
          await tapText(t, button);
          if (button == 'Book as confirmed') {
            await t.tap(find.widgetWithText(FilledButton, button));
            await t.pumpAndSettle();
          }
          expect(sentBody(app, 'POST', path)['shown'], 'weeks $had');
          expect(find.text('test message for shown_changed'), findsOneWidget);
          expect(find.text('Week ${had + 1} is skipped.'), findsOneWidget);
          await tapText(t, button);
          if (button == 'Book as confirmed') {
            await t.tap(find.widgetWithText(FilledButton, button));
            await t.pumpAndSettle();
          }
          final again = app.requestsTo('POST', path).last;
          expect((again.data as Map)['shown'], 'weeks ${had + 1}');
        });
      }

      testPhone('a weekly lesson is offered in the words the check sends for '
          'it, and booked as weekly', (t) async {
        const weekly = {
          'allowed': true,
          'button': 'Book as confirmed',
          'line':
              'Has Lisa already agreed to this weekly lesson? Book it as '
              "confirmed and Lisa doesn't need to accept. The lessons are "
              "paid with Lisa's tennis credit, 5 h now, then by Lisa's saved "
              'card.',
          'question': 'Book this weekly lesson as confirmed?',
          'lines': [
            "Only do this if Lisa has agreed to it. Lisa isn't asked to "
                'accept.',
            "The lessons are paid with Lisa's tennis credit, 5 h now. No "
                'card is charged while the credit lasts.',
            "Once the credit runs out, each lesson is paid by Lisa's saved "
                'card. If Lisa has no saved card, that lesson goes to Lisa as '
                'a lesson link to accept and pay, and you are told.',
            'Lisa is told now and can cancel free for 24 hours. After that, '
                'your usual cancellation rules apply.',
          ],
          'heading': 'Send a lesson or book it as confirmed',
          'price_note':
              'If you send it, Lisa sees the price before accepting. If you '
              'book it as confirmed, the lessons are paid with Lisa\'s tennis '
              "credit, 5 h now, then by Lisa's saved card.",
        };
        const weeklyNotice =
            "Chloe's weekly lesson, Sundays at 9:00 am from Sun 13 Dec, is "
            'booked. Lisa has been told and can cancel free until Sun 13 '
            'Dec, 8:45 am.';
        final app = await open(
          t,
          linksApp(
            reply: (o) {
              if (o.method == 'POST') {
                return o.path == '/api/v1/coach/lessons'
                    ? jsonReply(201, {
                        'lesson_id': lessonId,
                        'notice': weeklyNotice,
                      })
                    : null;
              }
              if (!o.path.endsWith('/check')) return null;
              final asked = o.queryParameters.containsKey('student[payer_id]');
              final repeats = o.queryParameters['repeats'] == 'true';
              return jsonReply(200, {
                ...checkJson(),
                'confirm': asked ? (repeats ? weekly : offerJson) : null,
              });
            },
          ),
          Routes.lessonLink,
        );
        await tapText(t, 'Lisa Moh');
        expect(find.text(offerJson['line']! as String), findsOneWidget);

        // Turning Repeats on asks again, and the weekly words take over.
        await t.ensureVisible(find.text('Repeats'));
        await t.tap(find.text('Repeats'));
        await t.pumpAndSettle();
        expect(find.text(weekly['line']! as String), findsOneWidget);
        expect(find.text(offerJson['line']! as String), findsNothing);
        expect(find.text(weekly['price_note']! as String), findsOneWidget);
        expect(find.text(r'S$80 a lesson'), findsOneWidget);

        await typeIn(t, 'Place', 'Condo court');
        await tapText(t, 'Book as confirmed');
        expect(
          find.text('Book this weekly lesson as confirmed?'),
          findsOneWidget,
        );
        for (final line in weekly['lines']! as List<String>) {
          expect(find.text(line), findsOneWidget);
        }
        await t.tap(find.widgetWithText(FilledButton, 'Book as confirmed'));
        await t.pumpAndSettle();
        final sent = sentBody(app, 'POST', '/api/v1/coach/lessons');
        expect(sent['repeats'], isTrue);
        expect(sent['student'], {'learner_id': 'l1', 'payer_id': 'p1'});
        expect(app.requestsTo('POST', '/api/v1/coach/lesson_links'), isEmpty);
        expect(find.text(weeklyNotice), findsOneWidget);
      });
    });

    testPhone('a new student, place left to them', (t) async {
      final app = await open(
        t,
        linksApp(
          reply: (o) => o.method == 'POST' && o.path.endsWith('lesson_links')
              ? errorReply(422, 'link_length')
              : null,
        ),
        Routes.lessonLink,
      );
      await tapText(t, 'Send lesson link');
      expect(find.text('Choose the student.'), findsOneWidget);

      await tapText(t, 'New student');
      await tapText(t, 'Send lesson link');
      expect(
        find.text('Type the place, or leave it to the student.'),
        findsOneWidget,
      );
      expect(app.requestsTo('POST', '/api/v1/coach/lesson_links'), isEmpty);

      await tapText(t, 'For a child');
      await tapText(t, 'Leave it to the student');
      expect(field('Place'), findsNothing);
      // The price is asked for again: a place the student chooses has no
      // distance charge.
      expect(
        app
            .requestsTo('GET', '/api/v1/coach/lesson_links/check')
            .last
            .queryParameters['place_chosen_by'],
        'student',
      );
      await tapText(t, 'Send lesson link');
      final body = sentBody(app, 'POST', '/api/v1/coach/lesson_links');
      expect(body['student'], {'new': true, 'for_child': true});
      expect(body['place_chosen_by'], 'student');
      // The API's sentence shows, and the form stays.
      expect(find.text('test message for link_length'), findsOneWidget);
      expect(find.text('Send a lesson link'), findsOneWidget);
    });

    testPhone('the price is asked for again with the place picked', (t) async {
      final app = await open(
        t,
        linksApp(
          reply: (o) => switch ((o.method, o.path)) {
            ('GET', '/api/v1/places') || ('POST', '/api/v1/places/search') =>
              jsonReply(200, readExample('places')),
            ('POST', '/api/v1/places') => jsonReply(200, {
              'place': {
                'id': 'place-1',
                'address': 'Kallang Tennis Centre, 52 Stadium Rd, Singapore',
              },
            }),
            ('GET', '/api/v1/coach/lesson_links/check')
                when o.queryParameters['place_id'] == 'place-1' =>
              jsonReply(200, {
                ...checkJson(),
                'price': r'S$110',
                'price_line':
                    r'Includes your S$30 distance charge: the place is 5 km '
                    'or more from where your trips start.',
              }),
            _ => null,
          },
        ),
        Routes.lessonLink,
      );
      expect(find.text('No distance charge.'), findsOneWidget);

      await t.enterText(field('Place'), 'kall');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('place-suggestion-0')));
      await t.pumpAndSettle();
      final check = app
          .requestsTo('GET', '/api/v1/coach/lesson_links/check')
          .last;
      expect(check.queryParameters['place_chosen_by'], 'coach');
      expect(check.queryParameters['place_id'], 'place-1');
      expect(find.text(r'S$110'), findsOneWidget);
      expect(
        find.textContaining(r'Includes your S$30 distance charge'),
        findsOneWidget,
      );
    });

    testPhone('without a start for the trips there is a way to pick one', (
      t,
    ) async {
      final app = await open(
        t,
        linksApp(
          reply: (o) => switch ((o.method, o.path)) {
            ('GET', '/api/v1/coach/lesson_links/check') => jsonReply(200, {
              ...checkJson(),
              'price_line': 'No distance charge: pick where your trips start.',
              'price_line_opens': 'trips_start',
            }),
            ('GET', '/api/v1/coach/settings') => jsonReply(
              200,
              readExample('coach_settings'),
            ),
            _ => null,
          },
        ),
        Routes.lessonLink,
      );
      int checks() =>
          app.requestsTo('GET', '/api/v1/coach/lesson_links/check').length;
      final before = checks();
      await tapText(t, 'Pick where your trips start');
      expect(find.text('Distance charge'), findsWidgets);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(checks(), greaterThan(before));
    });

    testPhone('a rate for this link only is checked and sent', (t) async {
      final app = await open(t, linksApp(), Routes.lessonLink);
      expect(find.text('80'), findsOneWidget);
      expect(
        find.text('Your usual rate. Change it for this link only.'),
        findsOneWidget,
      );

      await tapText(t, 'Lisa Moh');
      await typeIn(t, 'Place', 'Condo court');
      // The lowest rate follows HiCoach's fee, so only the API checks it.
      await typeIn(t, r'Hourly rate (S$)', '1000.01');
      expect(
        find.text(r'Type a rate up to S$1,000 an hour, such as 80.'),
        findsWidgets,
      );
      await tapText(t, 'Send lesson link');
      expect(app.requestsTo('POST', '/api/v1/coach/lesson_links'), isEmpty);

      await typeIn(t, r'Hourly rate (S$)', '60');
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(
        app
            .requestsTo('GET', '/api/v1/coach/lesson_links/check')
            .last
            .queryParameters['hourly_rate_cents'],
        '6000',
      );
      expect(
        find.text(r'For this link only. Your usual rate is S$80 an hour.'),
        findsOneWidget,
      );
      await tapText(t, 'Send lesson link');
      expect(
        sentBody(
          app,
          'POST',
          '/api/v1/coach/lesson_links',
        )['hourly_rate_cents'],
        6000,
      );
    });

    testPhone('the rate box says what the coach receives; Use takes the '
        'suggested rate for this link', (t) async {
      final app = await open(t, linksApp(), Routes.lessonLink);
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      // The coach's usual rate is in the box, so it is asked about.
      expect(app.requestsTo('GET', priceAdvicePath).single.queryParameters, {
        'rate_cents': '8000',
      });
      expect(
        find.text(priceAdviceJson['receive_line']! as String),
        findsOneWidget,
      );

      await tapText(t, r'Use S$85');
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(
        t.widget<TextField>(field(r'Hourly rate (S$)')).controller!.text,
        '85',
      );
      expect(
        app
            .requestsTo('GET', '/api/v1/coach/lesson_links/check')
            .last
            .queryParameters['hourly_rate_cents'],
        '8500',
      );
      expect(
        find.text(r'For this link only. Your usual rate is S$80 an hour.'),
        findsOneWidget,
      );
    });

    testPhone('a coach of one sport is not asked which', (t) async {
      final app = await open(t, linksApp(), Routes.lessonLink);
      expect(find.text('Sport'), findsNothing);
      expect(find.text(r'S$80'), findsOneWidget);
      final checks = app.requestsTo('GET', checkPath);
      expect(checks.single.queryParameters, isNot(contains('sport_id')));
    });

    testPhone('a coach of two sports picks one, and its rate loads', (t) async {
      final app = await open(
        t,
        linksApp(
          reply: (o) =>
              twoSportsReply(o) ??
              (o.method == 'POST' && o.path.endsWith('lesson_links')
                  ? jsonReply(201, {'lesson_id': lessonId, 'link': linkJson})
                  : null),
        ),
        Routes.lessonLink,
      );
      // It starts with the first sport, and never asks without one.
      expect(find.text('Sport'), findsOneWidget);
      expect(find.text('Tennis'), findsOneWidget);
      expect(
        app
            .requestsTo('GET', checkPath)
            .map((r) => r.queryParameters['sport_id']),
        [tennisId],
      );
      expect(boxText(t, rateLabel), '80');

      await pickSport(t, 'Pickleball');
      expect(boxText(t, rateLabel), '60');
      expect(
        find.textContaining('Leave it empty for "Pickleball lesson"'),
        findsOneWidget,
      );
      final check = app.requestsTo('GET', checkPath).last.queryParameters;
      expect(check['sport_id'], pickleballId);
      expect(check, isNot(contains('hourly_rate_cents')));

      await tapText(t, 'Lisa Moh');
      await typeIn(t, 'Place', 'Condo court');
      await tapText(t, 'Send lesson link');
      final body = sentBody(app, 'POST', '/api/v1/coach/lesson_links');
      expect(body['sport_id'], pickleballId);
      expect(body, isNot(contains('hourly_rate_cents')));
    });

    testPhone('a rate typed for the link stays when the sport changes', (
      t,
    ) async {
      final app = await open(
        t,
        linksApp(reply: twoSportsReply),
        Routes.lessonLink,
      );
      await typeIn(t, rateLabel, '95');
      await t.pump(const Duration(milliseconds: 500));
      await pickSport(t, 'Pickleball');
      expect(boxText(t, rateLabel), '95');
      expect(
        find.text(r'For this link only. Your usual rate is S$60 an hour.'),
        findsOneWidget,
      );
      expect(
        app.requestsTo('GET', checkPath).last.queryParameters,
        containsPair('hourly_rate_cents', '9500'),
      );

      // Typed back to the sport's own rate, it goes with the sport.
      await typeIn(t, rateLabel, '60');
      await t.pump(const Duration(milliseconds: 500));
      await pickSport(t, 'Tennis');
      expect(boxText(t, rateLabel), '80');
    });

    testPhone("a sport with no rate yet shows the server's sentence", (
      t,
    ) async {
      await open(
        t,
        linksApp(reply: (o) => twoSportsReply(o, pickleballRate: null)),
        Routes.lessonLink,
      );
      await pickSport(t, 'Pickleball');
      expect(find.text(rateNeeded), findsOneWidget);
      expect(boxText(t, rateLabel), isEmpty); // not Tennis's S$80

      await pickSport(t, 'Tennis');
      expect(find.text(rateNeeded), findsNothing);
      expect(boxText(t, rateLabel), '80');
    });

    testPhone('a sport with no rate yet leads to setting it', (t) async {
      int? rate;
      await open(
        t,
        linksApp(reply: (o) => twoSportsReply(o, pickleballRate: rate)),
        Routes.lessonLink,
      );
      await pickSport(t, 'Pickleball');
      expect(find.text('Try again'), findsNothing);
      await t.ensureVisible(find.text('Set your rate'));
      await t.tap(find.text('Set your rate'));
      await t.pumpAndSettle();
      expect(find.text('Your rate'), findsOneWidget);
      rate = 6000;
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(boxText(t, rateLabel), '60');
    });

    testPhone('a coach with no sport is asked for one before the form', (
      t,
    ) async {
      final sports = sportsJson()..['sports'] = <dynamic>[];
      final app = await open(
        t,
        linksApp(
          reply: (o) =>
              o.path == '/api/v1/coach/sports' ? jsonReply(200, sports) : null,
        ),
        Routes.lessonLink,
      );
      expect(find.text('First, add your sport'), findsOneWidget);
      expect(find.text('Send lesson link'), findsNothing);
      await t.tap(find.text('Group class'));
      await t.pumpAndSettle();
      expect(find.text('First, add your sport'), findsOneWidget);
      expect(find.text('Create class link'), findsNothing);
      expect(app.requestsTo('GET', checkPath), isEmpty);
      await t.tap(find.text('Add your sport'));
      await t.pumpAndSettle();
      expect(find.text('What do you teach?'), findsOneWidget);
    });

    testPhone('a coach whose only sport has no rate sets it first', (t) async {
      final sports = sportsJson();
      (sports['sports'] as List<dynamic>).first['hourly_rate_cents'] = null;
      await open(
        t,
        linksApp(
          reply: (o) =>
              o.path == '/api/v1/coach/sports' ? jsonReply(200, sports) : null,
        ),
        Routes.lessonLink,
      );
      expect(find.text('First, set your hourly rate'), findsOneWidget);
      expect(find.text('Send lesson link'), findsNothing);
      await t.tap(find.text('Set your rate'));
      await t.pumpAndSettle();
      expect(find.text('Your rate'), findsOneWidget);
    });

    testPhone('starts with a sport that has a rate', (t) async {
      final sports = sportsJson(two: true, pickleballRate: 6000);
      (sports['sports'] as List<dynamic>).first['hourly_rate_cents'] = null;
      await open(
        t,
        linksApp(
          reply: (o) => o.path == '/api/v1/coach/sports'
              ? jsonReply(200, sports)
              : twoSportsReply(o),
        ),
        Routes.lessonLink,
      );
      expect(find.text('Pickleball'), findsOneWidget);
      expect(boxText(t, rateLabel), '60');
    });

    testPhone('sports that fail to load are asked for again', (t) async {
      var fails = 1;
      await open(
        t,
        linksApp(
          reply: (o) => o.path == '/api/v1/coach/sports' && fails-- > 0
              ? errorReply(500, 'server_error')
              : twoSportsReply(o),
        ),
        Routes.lessonLink,
      );
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(find.text('Sport'), findsOneWidget);
      expect(boxText(t, rateLabel), '80');
    });

    testPhone('opened for a student, New lesson starts with them', (t) async {
      final app = await open(t, linksApp(), Routes.lessonLinkFor('l1', 'p1'));
      expect(find.text('Lisa Moh'), findsOneWidget);
      expect(find.text('Parent of Chloe · 9 this year'), findsOneWidget);
      expect(find.text('Change'), findsOneWidget);
      expect(
        app.requestsTo('GET', '/api/v1/coach/students').first.queryParameters,
        {'payer_id': 'p1', 'for_lesson': 'true'},
      );
    });

    testPhone('opened for a student, Change lists all the students', (t) async {
      const marcus = {
        'learner_id': 'l2',
        'payer_id': 'p2',
        'name': 'Marcus Tan',
        'learner_name': 'Marcus Tan',
        'learner_age': null,
        'line': null,
        'for_child': false,
      };
      await open(
        t,
        linksApp(
          reply: (o) =>
              o.method == 'GET' &&
                  o.path == '/api/v1/coach/students' &&
                  !o.queryParameters.containsKey('payer_id')
              ? jsonReply(200, {
                  'students': [...studentsJson['students']!, marcus],
                })
              : null,
        ),
        Routes.lessonLinkFor('l1', 'p1'),
      );
      await tapText(t, 'Change');
      expect(find.text('Marcus Tan'), findsOneWidget);
    });

    testPhone('a student with no name yet books the court as "The student"', (
      t,
    ) async {
      final student =
          deepCopy(studentsJson['students']!.first) as Map<String, dynamic>
            ..['name'] = 'New student'
            ..['learner_name'] = 'New student';
      await open(
        t,
        linksApp(
          reply: (o) => o.method == 'GET' && o.path == '/api/v1/coach/students'
              ? jsonReply(200, {
                  'students': [student],
                })
              : null,
        ),
        Routes.lessonLinkFor(
          '${student['learner_id']}',
          '${student['payer_id']}',
        ),
      );
      expect(find.text('Change'), findsOneWidget);
      expect(find.text('The student'), findsOneWidget);
      expect(find.text('the student'), findsNothing);
    });

    testPhone('opened for a student no longer found, the coach picks', (
      t,
    ) async {
      await open(t, linksApp(), Routes.lessonLinkFor('gone', 'p1'));
      expect(find.text('Change'), findsNothing);
      expect(find.text('Search your students'), findsOneWidget);
    });

    testPhone('searching asks the API with the words typed', (t) async {
      final app = await open(t, linksApp(), Routes.lessonLink);
      await t.enterText(find.byType(TextField).first, 'chl');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      // In the body: a name stays out of the address.
      final asked = app
          .requestsTo('POST', '/api/v1/coach/students/search')
          .single;
      expect(asked.data, {'query': 'chl', 'for_lesson': true});
      expect(asked.queryParameters, isEmpty);
    });

    group('a slow answer about a student', () {
      Map<String, dynamic> marcus() => {
        ...studentsJson['students']!.single,
        'learner_id': 'l2',
        'payer_id': 'p2',
        'name': 'Marcus Tan',
      };

      testPhone('to words since typed over is not shown', (t) async {
        final slow = Completer<void>();
        await open(
          t,
          linksApp(
            reply: (o) =>
                o.path == '/api/v1/coach/students/search' &&
                    (o.data as Map)['query'] == 'mar'
                ? slow.future.then(
                    (_) => jsonReply(200, {
                      'students': [marcus()],
                    }),
                  )
                : null,
          ),
          Routes.lessonLink,
        );
        for (final words in ['mar', 'lis']) {
          await t.enterText(find.byType(TextField).first, words);
          await t.pump(const Duration(milliseconds: 400));
        }
        await t.pumpAndSettle();
        expect(find.text('Lisa Moh'), findsOneWidget);
        slow.complete();
        await t.pumpAndSettle();
        expect(find.text('Lisa Moh'), findsOneWidget);
        expect(find.text('Marcus Tan'), findsNothing);
      });

      testPhone("doesn't undo that the coach picked a new one", (t) async {
        final slow = Completer<void>();
        final app = linksApp(
          reply: (o) =>
              o.method == 'GET' &&
                  o.path == '/api/v1/coach/students' &&
                  o.queryParameters.containsKey('payer_id')
              ? slow.future.then(
                  (_) => jsonReply(200, {
                    'students': [marcus()],
                  }),
                )
              : null,
        );
        await app.pump(t);
        app.container
            .read(routerProvider)
            .push(Routes.lessonLinkFor('l2', 'p2'));
        // The list is still being read, too.
        await t.pump();
        await t.pump(const Duration(seconds: 1));
        await t.tap(find.text('New student'));
        await t.pump(const Duration(seconds: 1));
        slow.complete();
        await t.pumpAndSettle();
        expect(find.text('Marcus Tan'), findsNothing);
        expect(find.text('New student'), findsOneWidget);
      });
    });

    testPhone('a search nobody matches says so', (t) async {
      final app = linksApp(
        reply: (o) => o.path == '/api/v1/coach/students/search'
            ? jsonReply(200, {'students': <Object?>[]})
            : null,
      );
      await open(t, app, Routes.lessonLink);
      expect(find.text('No student or parent with that name.'), findsNothing);
      await t.enterText(find.byType(TextField).first, 'zoe');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(find.text('No student or parent with that name.'), findsOneWidget);
      expect(find.text('New student'), findsOneWidget);
      // Someone only invited isn't on the list: the coach reads where to go.
      expect(find.textContaining('even if you invited them'), findsOneWidget);
    });

    testPhone('a coach with no students yet is not told a search failed', (
      t,
    ) async {
      final app = linksApp(
        reply: (o) => o.path == '/api/v1/coach/students'
            ? jsonReply(200, {'students': <Object?>[]})
            : null,
      );
      await open(t, app, Routes.lessonLink);
      expect(find.text('No student or parent with that name.'), findsNothing);
      expect(find.text('New student'), findsOneWidget);
    });

    testPhone('with more students than fit, says only the first are shown', (
      t,
    ) async {
      ResponseBody many(int count) => jsonReply(200, {
        'students': [
          for (var i = 1; i <= count; i++)
            {
              'learner_id': 'm$i',
              'payer_id': 'm$i',
              'name': 'Student $i',
              'learner_name': 'Student $i',
              'line': null,
              'for_child': false,
            },
        ],
      });
      final app = linksApp(
        reply: (o) => switch (o.path) {
          '/api/v1/coach/students' => many(9),
          '/api/v1/coach/students/search' => many(8),
          _ => null,
        },
      );
      await open(t, app, Routes.lessonLink);
      expect(find.text('Student 8'), findsOneWidget);
      expect(find.text('Student 9'), findsNothing);
      expect(
        find.text('Showing the first 8. Search by name to find the rest.'),
        findsOneWidget,
      );
      // All 8 that match are on show, so nothing is left to say.
      await t.enterText(find.byType(TextField).first, 'student');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(find.text('Student 8'), findsOneWidget);
      expect(find.textContaining('Showing the first'), findsNothing);
    });

    testPhone('students that fail to load can be tried again', (t) async {
      var down = true;
      final app = linksApp(
        reply: (o) => down && o.path == '/api/v1/coach/students'
            ? errorReply(500, 'down')
            : null,
      );
      await open(t, app, Routes.lessonLink);
      expect(find.text("Couldn't load your students."), findsOneWidget);
      down = false;
      await tapText(t, 'Try again');
      expect(find.text("Couldn't load your students."), findsNothing);
      expect(find.text('Lisa Moh'), findsOneWidget);
    });
  });

  group('waiting link on the lesson', () {
    testPhone('a link that could not be copied is said', (t) async {
      await pumpLesson(
        t,
        change: (j) => j['link'] = lessonWithLink()['link'],
        overrides: [
          sharingProvider.overrideWithValue(FakeSharing(copies: false)),
        ],
      );
      await tapText(t, 'Share the link again');
      await t.tap(find.text('Copy'));
      await t.pumpAndSettle();
      expect(find.text(copyRefused), findsOneWidget);
      expect(find.text('Link copied'), findsNothing);
    });

    testPhone('says who it waits for and shares again', (t) async {
      final sharing = FakeSharing(opens: false);
      await pumpLesson(
        t,
        change: (j) => j['link'] = lessonWithLink()['link'],
        overrides: [sharingProvider.overrideWithValue(sharing)],
      );
      expect(find.text('Waiting for Lisa Moh to accept'), findsOneWidget);
      expect(
        find.textContaining('Others can still book this time'),
        findsOneWidget,
      );
      await tapText(t, 'Share the link again');
      expect(find.text('hicoach.app/l/K7QM4-XP2RD'), findsOneWidget);
      await t.tap(find.text('Copy'));
      await t.pumpAndSettle();
      expect(sharing.copied, [linkJson['url']]);
      // On the sheet, not on the page it covers.
      expect(find.text('Link copied').hitTestable(), findsOneWidget);
      await t.tap(find.text('WhatsApp'));
      await t.pumpAndSettle();
      expect(
        find
            .text("Couldn't open that app. Copy the link instead.")
            .hitTestable(),
        findsOneWidget,
      );
      await t.tap(find.text('More'));
      await t.pumpAndSettle();
      expect(sharing.shared, [linkJson['message']]);
      // On an iPad the sheet comes out of the button, not the screen's middle.
      expect(
        sharing.from.single.contains(t.getCenter(find.text('More'))),
        isTrue,
      );
    });

    testPhone('a lesson without a link has no waiting block', (t) async {
      await pumpLesson(t);
      expect(find.text('Share the link again'), findsNothing);
    });
  });

  group('Edit details', () {
    testPhone('sends only what changed, for the scope chosen', (t) async {
      final lesson =
          deepCopy(readExample('coach_lesson')) as Map<String, dynamic>;
      final app = await open(
        t,
        linksApp(
          lesson: lesson,
          reply: (o) => o.method == 'PATCH'
              ? jsonReply(200, {...lesson, 'title': 'Serve practice'})
              : null,
        ),
        Routes.lesson(lessonId),
      );
      await tapText(t, 'Edit details');
      expect(find.text('Change which lessons?'), findsOneWidget);
      await tapText(t, 'This and all future lessons');
      final readAgain = await holdPages(t, app);
      await typeIn(t, 'Title', 'Serve practice');
      await tapText(t, 'Save');
      // Home and Schedule show the lesson too.
      expect(readAgain(), containsAll(['home', 'schedule']));
      expect(sentBody(app, 'PATCH', '/api/v1/coach/lessons/$lessonId'), {
        'scope': 'all_later',
        'title': 'Serve practice',
      });
      expect(find.text('Serve practice'), findsOneWidget);
    });

    // A new coach's first lesson, 25 Dec 2026: "You" looked picked when
    // nobody had said, so neither the coach nor the student booked a court.
    testPhone('who books the court is nobody until one is picked', (t) async {
      final lesson =
          deepCopy(readExample('coach_lesson')) as Map<String, dynamic>;
      lesson['court_booker'] = null;
      lesson['edit'] = {
        'scopes': ['this_lesson'],
      };
      final app = await open(
        t,
        linksApp(
          lesson: lesson,
          reply: (o) => o.method == 'PATCH' ? jsonReply(200, lesson) : null,
        ),
        Routes.lesson(lessonId),
      );
      await tapText(t, 'Edit details');
      final court = find.byType(HcSegmentedControl);
      expect(t.widget<HcSegmentedControl>(court).selectedIndex, isNull);
      expect(find.text('Not decided yet.'), findsOneWidget);

      await tapText(t, 'You');
      expect(find.text('Not decided yet.'), findsNothing);
      await tapText(t, 'Save');
      expect(sentBody(app, 'PATCH', '/api/v1/coach/lessons/$lessonId'), {
        'scope': 'this_lesson',
        'court_booker': 'coach',
      });
    });

    testPhone('a note rewritten since on another phone is shown under what was '
        'typed, and only then replaced', (t) async {
      final lesson =
          deepCopy(readExample('coach_lesson')) as Map<String, dynamic>;
      lesson['edit'] = {
        'scopes': ['this_lesson'],
      };
      (lesson['notes'] as Map<String, dynamic>)['for_student'] = 'Bring balls';
      final app = await open(
        t,
        linksApp(
          lesson: lesson,
          reply: (o) => o.method != 'PATCH'
              ? null
              : ((o.data as Map)['shown'] as Map)['note_for_student'] ==
                    'Bring water'
              ? jsonReply(200, lesson)
              : jsonReply(409, {
                  'error': {
                    'code': 'note_changed',
                    'message': 'changed since',
                    'notes': {'note_for_student': 'Bring water'},
                  },
                }),
        ),
        Routes.lesson(lessonId),
      );
      await tapText(t, 'Edit details');
      await t.enterText(
        find.widgetWithText(TextField, 'Bring balls'),
        'Bring a hat',
      );
      await tapText(t, 'Save');
      expect(find.text('Bring a hat'), findsOneWidget);
      expect(find.text('Bring water'), findsOneWidget);
      expect(find.byType(HcNoteNow), findsOneWidget);
      // The lesson's page has the older note too, so it is read again.
      expect(
        app.requestsTo('GET', '/api/v1/coach/lessons/$lessonId'),
        hasLength(2),
      );

      await tapText(t, 'Save');
      expect(
        app.requestsTo('PATCH', '/api/v1/coach/lessons/$lessonId'),
        hasLength(2),
      );
      expect(find.byType(HcNoteNow), findsNothing);
      expect(find.text('Go back'), findsNothing);
    });

    // First week in the browser, 24 Dec 2026: Esc, a press beside the sheet
    // and the browser's Back threw away what was typed.
    testPhone('closing it, or its page, with words typed asks first', (
      t,
    ) async {
      final lesson =
          deepCopy(readExample('coach_lesson')) as Map<String, dynamic>;
      lesson['edit'] = {
        'scopes': ['this_lesson'],
      };
      final app = await open(
        t,
        linksApp(lesson: lesson),
        Routes.lesson(lessonId),
      );
      await tapText(t, 'Edit details');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('Save'), findsNothing);

      await tapText(t, 'Edit details');
      await typeIn(t, 'Title', 'Serve practice');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
      await tapText(t, 'Keep writing');
      expect(find.text('Serve practice'), findsOneWidget);

      // The browser's Back: its address changes first.
      final shown = TypedText.address;
      TypedText.address = () => Routes.schedule;
      addTearDown(() => TypedText.address = shown);
      app.container.read(routerProvider).go(Routes.schedule);
      await t.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
      await tapText(t, 'Keep writing');
      expect(find.text('Serve practice'), findsOneWidget);
      TypedText.address = shown;

      await tapText(t, 'Go back');
      await tapText(t, 'Leave');
      expect(find.text('Save'), findsNothing);
      expect(find.text('Edit details'), findsOneWidget);
    });

    testPhone('the price of one lesson goes down, never up', (t) async {
      final lesson =
          deepCopy(readExample('coach_lesson')) as Map<String, dynamic>;
      const hint = 'For this lesson only. You can lower it.';
      const received = r'For a 1-hour lesson you receive S$56.84.';
      lesson['edit'] = {
        'scopes': ['this_lesson', 'all_later'],
        'price': {'hourly_rate_cents': 8000, 'hint': hint},
      };
      final app = await open(
        t,
        linksApp(
          lesson: lesson,
          reply: (o) => switch ((o.method, o.path)) {
            ('PATCH', _) => jsonReply(200, lesson),
            ('GET', priceAdvicePath) => jsonReply(200, const {
              'receive_line': received,
              'advice_line': null,
              'suggested_cents': null,
              'use_label': null,
            }),
            _ => null,
          },
        ),
        Routes.lesson(lessonId),
      );
      // Several lessons at once have no price to change.
      await tapText(t, 'Edit details');
      await tapText(t, 'This and all future lessons');
      expect(find.text(r'S$ an hour'), findsNothing);
      await tapText(t, 'Go back');

      await tapText(t, 'Edit details');
      await tapText(t, 'This lesson only');
      expect(find.text(hint), findsOneWidget);
      for (final wrong in ['90', '', 'sixty']) {
        await typeIn(t, r'S$ an hour', wrong);
        await tapText(t, 'Save');
        expect(
          find.text(r'Type a price up to S$80. It can only go down.'),
          findsOneWidget,
        );
      }
      await typeIn(t, r'S$ an hour', '60');
      await t.pump();
      expect(find.textContaining('It can only go down.'), findsNothing);
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      // What the coach receives of it, at this lesson's own fee.
      expect(find.text(received), findsOneWidget);
      expect(app.requestsTo('GET', priceAdvicePath).last.queryParameters, {
        'rate_cents': '6000',
        'lesson': lessonId,
      });
      await tapText(t, 'Save');
      expect(sentBody(app, 'PATCH', '/api/v1/coach/lessons/$lessonId'), {
        'scope': 'this_lesson',
        'hourly_rate_cents': 6000,
      });
    });

    testPhone('a link for a new student says "the student", not "New"', (
      t,
    ) async {
      final lesson =
          deepCopy(readExample('coach_lesson')) as Map<String, dynamic>;
      (lesson['lesson'] as Map<String, dynamic>)
        ..['learner_name'] = 'New student'
        ..['payer_name'] = null;
      lesson['edit'] = {
        'scopes': ['this_lesson'],
      };
      await open(t, linksApp(lesson: lesson), Routes.lesson(lessonId));
      await tapText(t, 'Edit details');
      expect(find.text('The student'), findsOneWidget);
      expect(find.text('Note for the student'), findsWidgets);
      expect(find.text('New'), findsNothing);
      expect(find.textContaining('for New'), findsNothing);
    });

    testPhone('a new place says its distance charge before saving', (t) async {
      final lesson =
          deepCopy(readExample('coach_lesson')) as Map<String, dynamic>;
      lesson['edit'] = {
        'scopes': ['this_lesson'],
      };
      final charge = readExample('coach_place_charge') as Map<String, dynamic>;
      final path = '/api/v1/coach/lessons/$lessonId/place_charge';
      final app = await open(
        t,
        linksApp(
          lesson: lesson,
          reply: (o) => o.path == path ? jsonReply(200, charge) : null,
        ),
        Routes.lesson(lessonId),
      );
      await tapText(t, 'Edit details');
      await typeIn(t, 'Place', '');
      expect(find.text(charge['line'] as String), findsOneWidget);
      expect(sentBody(app, 'POST', path), {
        'scope': 'this_lesson',
        'location_name': '',
      });
      expect(
        app.requestsTo('PATCH', '/api/v1/coach/lessons/$lessonId'),
        isEmpty,
      );
    });

    testPhone('for all future lessons the form says so, and asks the distance '
        'charge for them all', (t) async {
      const path = '/api/v1/coach/lessons/$lessonId/place_charge';
      final app = await open(
        t,
        linksApp(
          lesson: deepCopy(readExample('coach_lesson')) as Map<String, dynamic>,
          reply: (o) => o.path == path
              ? jsonReply(200, readExample('coach_place_charge'))
              : null,
        ),
        Routes.lesson(lessonId),
      );
      await tapText(t, 'Edit details');
      await tapText(t, 'This and all future lessons');
      expect(find.text('This and all future lessons.'), findsOneWidget);
      expect(find.text('This lesson only.'), findsNothing);
      await typeIn(t, 'Place', '');
      expect(sentBody(app, 'POST', path), {
        'scope': 'all_later',
        'location_name': '',
      });
    });

    testPhone('a lesson outside a series skips the scope question', (t) async {
      final lesson =
          deepCopy(readExample('coach_lesson')) as Map<String, dynamic>;
      lesson['edit'] = {
        'scopes': ['this_lesson'],
      };
      final app = await open(
        t,
        linksApp(
          lesson: lesson,
          reply: (o) =>
              o.method == 'PATCH' ? errorReply(409, 'not_editable') : null,
        ),
        Routes.lesson(lessonId),
      );
      await tapText(t, 'Edit details');
      expect(find.text('Change which lessons?'), findsNothing);
      await typeIn(t, 'Your private note', 'Gate code 4821');
      await tapText(t, 'Save');
      expect(sentBody(app, 'PATCH', '/api/v1/coach/lessons/$lessonId'), {
        'scope': 'this_lesson',
        'private_note': 'Gate code 4821',
        'shown': {'private_note': (lesson['notes'] as Map)['private'] ?? ''},
      });
      expect(find.text('test message for not_editable'), findsOneWidget);
    });
  });

  group('Invite', () {
    testPhone('shows the booking page and the students to invite', (t) async {
      final sharing = FakeSharing();
      final app = await open(
        t,
        linksApp(overrides: [sharingProvider.overrideWithValue(sharing)]),
        Routes.invite,
      );
      expect(find.text('hicoach.app/daniel-reyes'), findsOneWidget);
      expect(
        find.textContaining('Hi Marcus, you can now book'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Students see your free times here and ask you for a lesson.',
        ),
        findsOneWidget,
      );
      expect(find.text('Ready to invite'), findsOneWidget);
      expect(find.text('1 student'), findsOneWidget);
      expect(find.text('Marcus Tan'), findsOneWidget);
      // No contacts picker in tests' default (not Chrome on Android).
      expect(find.text('Add from contacts'), findsNothing);
      await tapText(t, 'Copy');
      expect(sharing.copied, ['https://hicoach.app/daniel-reyes']);

      // On an iPad the phone's own share sheet points at the button tapped.
      final share = find.text('Share').hitTestable();
      await t.tap(share);
      await t.pumpAndSettle();
      expect(sharing.shared, [
        (inviteJson()['booking_page'] as Map)['message'],
      ]);
      // Copying and sharing each finish the set-up path's Invite step.
      expect(
        app.requestsTo('POST', '/api/v1/coach/setup/invite_done'),
        hasLength(2),
      );
      expect(sharing.from.single.contains(t.getCenter(share)), isTrue);
    });

    testPhone('a browser that refuses to copy is said, and the step stays', (
      t,
    ) async {
      final app = linksApp(
        overrides: [
          sharingProvider.overrideWithValue(FakeSharing(copies: false)),
        ],
      );
      await open(t, app, Routes.invite);
      await tapText(t, 'Copy');
      expect(find.text(copyRefused), findsOneWidget);
      expect(find.text('Address copied.'), findsNothing);
      expect(
        app.requestsTo('POST', '/api/v1/coach/setup/invite_done'),
        isEmpty,
      );
    });

    testPhone("a page students can't book on yet says what is missing, and "
        'opens it', (t) async {
      const line =
          "Students can't book on this page yet. Still to add: your weekly "
          'hours.';
      var bookable = false;
      final app = linksApp(
        reply: (o) {
          if (o.path != '/api/v1/coach/invited_students') return null;
          final json = inviteJson();
          return jsonReply(200, {
            ...json,
            'booking_page': {
              ...json['booking_page'] as Map<String, dynamic>,
              'to_book': bookable
                  ? null
                  : {
                      'step': 'hours',
                      'title': 'Set your hours so students can book',
                      'line': line,
                    },
            },
          });
        },
      );
      await open(t, app, Routes.invite);
      expect(find.text(line), findsOneWidget);
      await tapText(t, 'Set your hours');
      expect(find.text('Weekly hours'), findsOneWidget);
      bookable = true;
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text('hicoach.app/daniel-reyes'), findsOneWidget);
      expect(find.text(line), findsNothing);
      expect(find.text('Set your hours'), findsNothing);
    });

    testPhone('it says strangers can find the coach, when the server does', (
      t,
    ) async {
      final json = inviteJson();
      final app = linksApp(
        reply: (o) => o.path == '/api/v1/coach/invited_students'
            ? jsonReply(200, {
                ...json,
                'booking_page': {
                  ...json['booking_page'] as Map<String, dynamic>,
                  'find_coach_line': 'Strangers can find you.',
                },
              })
            : null,
      );
      await open(t, app, Routes.invite);
      expect(find.text('Strangers can find you.'), findsOneWidget);
    });

    testPhone('it asks where the trips start until the coach has picked it', (
      t,
    ) async {
      final settings = readExample('coach_settings')! as Map<String, dynamic>;
      final mine = settings['settings'] as Map<String, dynamic>;
      Future<void> openWith(String? placeId) => open(
        t,
        linksApp(
          reply: (o) => o.path == '/api/v1/coach/settings'
              ? jsonReply(200, {
                  ...settings,
                  'settings': {...mine, 'trips_start_place_id': placeId},
                })
              : null,
        ),
        Routes.invite,
      );
      const line =
          'Students who pick an area see the nearest coaches first. '
          'Add where your trips start.';
      await openWith('p1');
      expect(find.text('hicoach.app/daniel-reyes'), findsOneWidget);
      expect(find.text(line), findsNothing);
      await openWith(null);
      expect(find.text(line), findsOneWidget);
      await tapText(t, 'Pick where your trips start');
      expect(
        find.text('Where your trips start (an address or postal code)'),
        findsOneWidget,
      );
    });

    testPhone('Done asks before a half-typed student is lost', (t) async {
      await open(t, linksApp(), Routes.invite);
      await typeIn(t, 'Name', 'Ann Lee');
      await tapText(t, 'Done');
      await tapText(t, 'Keep writing');
      expect(find.text('Ann Lee'), findsOneWidget);
      await tapText(t, 'Done');
      await tapText(t, 'Leave');
      expect(find.text('Ann Lee'), findsNothing);
    });

    testPhone('Send on WhatsApp opens the chat and marks it sent', (t) async {
      final sharing = FakeSharing();
      final app = await open(
        t,
        linksApp(
          overrides: [sharingProvider.overrideWithValue(sharing)],
          reply: (o) => o.path.endsWith('/sent')
              ? jsonReply(200, inviteJson(sent: true))
              : null,
        ),
        Routes.invite,
      );
      await tapText(t, 'Send on WhatsApp');
      expect(sharing.opened.single.toString(), startsWith('https://wa.me/'));
      expect(
        app.requestsTo('POST', '/api/v1/coach/invited_students/s1/sent'),
        hasLength(1),
      );
      expect(find.text('Sent on WhatsApp'), findsOneWidget);
      expect(find.text('1 of 1 sent'), findsOneWidget);
    });

    testPhone('WhatsApp not opening leaves the student unsent', (t) async {
      final app = await open(
        t,
        linksApp(
          overrides: [
            sharingProvider.overrideWithValue(FakeSharing(opens: false)),
          ],
        ),
        Routes.invite,
      );
      await tapText(t, 'Send on WhatsApp');
      expect(find.text("Couldn't open WhatsApp."), findsOneWidget);
      expect(
        app.requestsTo('POST', '/api/v1/coach/invited_students/s1/sent'),
        isEmpty,
      );
    });

    testPhone('the first student added shows Send on WhatsApp, and sending '
        'finishes the step on the set-up path', (t) async {
      var added = false;
      var sent = false;
      final setup =
          deepCopy(readExample('coach_setup')) as Map<String, dynamic>;
      final app = linksApp(
        overrides: [sharingProvider.overrideWithValue(FakeSharing())],
        reply: (o) => switch ((o.method, o.path)) {
          ('GET', '/api/v1/coach/setup') => jsonReply(200, {
            ...setup,
            if (sent) ...{
              'label': '6 of 6 done',
              'done_count': 6,
              'complete': true,
              'next_step': null,
            },
          }),
          ('GET', '/api/v1/coach/invited_students') when !added => jsonReply(
            200,
            {...inviteJson(), 'students': <Object?>[]},
          ),
          ('POST', '/api/v1/coach/invited_students') => () {
            added = true;
            return jsonReply(201, inviteJson());
          }(),
          ('POST', '/api/v1/coach/invited_students/s1/sent') => () {
            sent = true;
            return jsonReply(200, inviteJson(sent: true));
          }(),
          _ => null,
        },
      );
      await open(t, app, Routes.setup);
      await tapText(t, 'Invite your students');
      await typeIn(t, 'Name', 'Marcus Tan');
      await typeIn(t, 'Mobile', '9123 4567');
      await tapText(t, 'Add student');
      await t.pumpAndSettle();
      final send = find.text('Send on WhatsApp').hitTestable();
      expect(send, findsOneWidget);

      await tapText(t, 'Done');
      expect(find.text('6 of 6 done'), findsNothing);
      await tapText(t, 'Invite your students');
      await tapText(t, 'Send on WhatsApp');
      await tapText(t, 'Done');
      expect(find.text('6 of 6 done'), findsOneWidget);
      expect(find.text('Go to Home'), findsOneWidget);
      expect(
        find.text('Skip any step and come back to it later.'),
        findsNothing,
      );
    });

    testPhone('Done on the keyboard while a student is being added adds '
        'nobody twice, and the next one stays typed', (t) async {
      final answer = Completer<ResponseBody>();
      final app = await open(
        t,
        linksApp(
          reply: (o) =>
              o.method == 'POST' && o.path.endsWith('invited_students')
              ? answer.future
              : null,
        ),
        Routes.invite,
      );
      await typeIn(t, 'Name', 'Ann Lee');
      await typeIn(t, 'Mobile', '9876 5432');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      await t.showKeyboard(find.widgetWithText(TextField, '9876 5432'));
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      await t.enterText(find.widgetWithText(TextField, 'Ann Lee'), 'Ben Ong');
      answer.complete(jsonReply(201, inviteJson()));
      await t.pumpAndSettle();
      expect(
        app.requestsTo('POST', '/api/v1/coach/invited_students'),
        hasLength(1),
      );
      expect(find.widgetWithText(TextField, 'Ben Ong'), findsOneWidget);
      expect(find.widgetWithText(TextField, '9876 5432'), findsNothing);
    });

    testPhone('a mobile number typed while a student is being added stays', (
      t,
    ) async {
      final answer = Completer<ResponseBody>();
      await open(
        t,
        linksApp(
          reply: (o) =>
              o.method == 'POST' && o.path.endsWith('invited_students')
              ? answer.future
              : null,
        ),
        Routes.invite,
      );
      await typeIn(t, 'Name', 'Ann Lee');
      await typeIn(t, 'Mobile', '9876 5432');
      await tapText(t, 'Add student');
      await typeIn(t, 'Mobile', '9111 2222');
      answer.complete(jsonReply(201, inviteJson()));
      await t.pumpAndSettle();
      expect(boxText(t, 'Name'), isEmpty);
      expect(boxText(t, 'Mobile'), '9111 2222');
    });

    testPhone('adding a student, and a wrong number', (t) async {
      var calls = 0;
      final app = await open(
        t,
        linksApp(
          reply: (o) {
            if (o.method != 'POST' || !o.path.endsWith('invited_students')) {
              return null;
            }
            calls++;
            return calls == 1
                ? errorReply(422, 'invite_mobile')
                : jsonReply(201, inviteJson());
          },
        ),
        Routes.invite,
      );
      await tapText(t, 'Add student');
      expect(find.text('Type the name and the mobile number.'), findsOneWidget);
      await typeIn(t, 'Name', 'Ann Lee');
      // Issue 263: the message goes once the coach starts putting it right.
      expect(find.text('Type the name and the mobile number.'), findsNothing);
      await typeIn(t, 'Mobile', '123');
      await tapText(t, 'Add student');
      expect(find.text('test message for invite_mobile'), findsOneWidget);
      await typeIn(t, 'Mobile', '9876 5432');
      await tapText(t, 'Add student');
      expect(
        app
            .requestsTo('POST', '/api/v1/coach/invited_students')
            .map((r) => r.data),
        [
          {'name': 'Ann Lee', 'mobile': '123'},
          {'name': 'Ann Lee', 'mobile': '9876 5432'},
        ],
      );
      expect(find.text('test message for invite_mobile'), findsNothing);
    });

    testPhone('a student whose answer is lost is added once', (t) async {
      var added = false;
      final app = await open(
        t,
        linksApp(
          reply: (o) {
            if (!o.path.endsWith('invited_students')) return null;
            if (o.method == 'POST') {
              added = true;
              return noAnswer(o);
            }
            final json = inviteJson();
            final marcus = (json['students'] as List).single as Map;
            return jsonReply(200, {
              ...json,
              'students': [
                marcus,
                if (added) {...marcus, 'id': 's2', 'name': 'Ann Lee'},
              ],
            });
          },
        ),
        Routes.invite,
      );
      await typeIn(t, 'Name', 'Ann Lee');
      await typeIn(t, 'Mobile', '9876 5432');
      await tapText(t, 'Add student');
      expect(
        app.requestsTo('POST', '/api/v1/coach/invited_students'),
        hasLength(1),
      );
      expect(find.text('Ann Lee'), findsOneWidget);
      expect(boxText(t, 'Name'), isEmpty);
    });

    testPhone('Add from contacts adds each one picked', (t) async {
      final app = await open(
        t,
        linksApp(
          overrides: [
            contactsPickerProvider.overrideWithValue(
              FakeContacts(const [
                PickedContact(name: 'Ann Lee', mobile: '+65 9876 5432'),
                PickedContact(name: 'Ben Ong', mobile: '+65 9111 2222'),
              ]),
            ),
          ],
          reply: (o) =>
              o.method == 'POST' && o.path.endsWith('invited_students')
              ? jsonReply(201, inviteJson())
              : null,
        ),
        Routes.invite,
      );
      await tapText(t, 'Add from contacts');
      expect(
        app
            .requestsTo('POST', '/api/v1/coach/invited_students')
            .map((r) => (r.data as Map)['name']),
        ['Ann Lee', 'Ben Ong'],
      );
    });

    testPhone('removing a student', (t) async {
      final app = await open(
        t,
        linksApp(
          reply: (o) =>
              o.method == 'DELETE' ? ResponseBody.fromString('', 204) : null,
        ),
        Routes.invite,
      );
      await t.tap(find.byTooltip('Remove Marcus Tan'));
      await t.pumpAndSettle();
      expect(
        app.requestsTo('DELETE', '/api/v1/coach/invited_students/s1'),
        hasLength(1),
      );
      expect(find.text('Marcus Tan'), findsNothing);
      expect(find.text('Ready to invite'), findsNothing);
    });

    testPhone("each student's buttons are for that student, and the count "
        'follows', (t) async {
      final sharing = FakeSharing();
      final json = inviteJson(sent: true);
      final marcus = (json['students'] as List).single as Map;
      final app = await open(
        t,
        linksApp(
          overrides: [sharingProvider.overrideWithValue(sharing)],
          reply: (o) {
            if (o.method == 'DELETE') return ResponseBody.fromString('', 204);
            if (!o.path.contains('/invited_students')) return null;
            return jsonReply(200, {
              ...json,
              'students': [
                marcus,
                {
                  ...marcus,
                  'id': 's2',
                  'name': 'Priya Lim',
                  'sent': false,
                  'whatsapp_url': 'https://wa.me/6598765432?text=Hi%20Priya',
                },
              ],
            });
          },
        ),
        Routes.invite,
      );
      expect(find.text('1 of 2 sent'), findsOneWidget);
      await tapText(t, 'Send on WhatsApp');
      expect(sharing.opened.single.path, '/6598765432');
      expect(
        app.requestsTo('POST', '/api/v1/coach/invited_students/s2/sent'),
        hasLength(1),
      );

      await t.ensureVisible(find.byTooltip('Remove Priya Lim'));
      await t.tap(find.byTooltip('Remove Priya Lim'));
      await t.pumpAndSettle();
      expect(
        app.requestsTo('DELETE', '/api/v1/coach/invited_students/s2'),
        hasLength(1),
      );
      expect(find.text('1 of 1 sent'), findsOneWidget);
    });

    testPhone('removing the only student sent to opens the set-up step again', (
      t,
    ) async {
      final app = await open(
        t,
        linksApp(
          reply: (o) => switch ((o.method, o.path)) {
            ('GET', '/api/v1/coach/setup') => jsonReply(
              200,
              readExample('coach_setup'),
            ),
            ('GET', '/api/v1/coach/invited_students') => jsonReply(200, {
              ...inviteJson(sent: true),
              'students': [
                ...inviteJson(sent: true)['students'] as List,
                {
                  ...(inviteJson()['students'] as List).single as Map,
                  'id': 's2',
                  'name': 'Priya Lim',
                },
              ],
            }),
            ('DELETE', _) => ResponseBody.fromString('', 204),
            _ => null,
          },
        ),
        Routes.setup,
      );
      await tapText(t, 'Invite your students');
      final read = app.requestsTo('GET', '/api/v1/coach/setup').length;
      await t.ensureVisible(find.byTooltip('Remove Marcus Tan'));
      await t.tap(find.byTooltip('Remove Marcus Tan'));
      await t.pumpAndSettle();
      expect(find.text('1 student'), findsOneWidget);
      await tapText(t, 'Done');
      expect(
        app.requestsTo('GET', '/api/v1/coach/setup').length,
        greaterThan(read),
      );
    });

    testPhone('a new address: one taken is said on its sheet, and the page '
        'shows the one saved', (t) async {
      var taken = true;
      var slug = 'daniel-reyes';
      Map<String, dynamic> page() => {
        ...inviteJson()['booking_page'] as Map<String, dynamic>,
        'slug': slug,
        'shown': 'hicoach.app/$slug',
      };
      final app = await open(
        t,
        linksApp(
          reply: (o) {
            if (o.path == '/api/v1/coach/invited_students') {
              return jsonReply(200, {...inviteJson(), 'booking_page': page()});
            }
            if (o.method != 'PATCH') return null;
            if (taken) return errorReply(422, 'slug_taken');
            slug = (o.data as Map)['slug'] as String;
            return jsonReply(200, page());
          },
        ),
        Routes.invite,
      );
      const box = 'Address: hicoach.app/…';
      await tapText(t, 'Change');
      expect(boxText(t, box), 'daniel-reyes');
      await typeIn(t, box, ' Daniel-Tennis ');
      await tapText(t, 'Save');
      expect(find.text('test message for slug_taken'), findsOneWidget);
      taken = false;
      await tapText(t, 'Save');
      expect(
        app
            .requestsTo('PATCH', '/api/v1/coach/booking_page')
            .map((r) => r.data),
        [
          {'slug': 'daniel-tennis'},
          {'slug': 'daniel-tennis'},
        ],
      );
      expect(find.text('Change your address'), findsNothing);
      expect(find.text('hicoach.app/daniel-tennis'), findsOneWidget);
    });

    testPhone('a contact refused is said by name, and the others are added', (
      t,
    ) async {
      final app = await open(
        t,
        linksApp(
          overrides: [
            contactsPickerProvider.overrideWithValue(
              FakeContacts(const [
                PickedContact(name: 'Ann Lee', mobile: '123'),
                PickedContact(name: 'Ben Ong', mobile: '+65 9111 2222'),
              ]),
            ),
          ],
          reply: (o) => o.method != 'POST'
              ? null
              : (o.data as Map)['name'] == 'Ann Lee'
              ? errorReply(422, 'invite_mobile')
              : jsonReply(201, inviteJson()),
        ),
        Routes.invite,
      );
      await tapText(t, 'Add from contacts');
      expect(
        find.text('Ann Lee: test message for invite_mobile'),
        findsOneWidget,
      );
      expect(
        app.requestsTo('POST', '/api/v1/coach/invited_students'),
        hasLength(2),
      );
    });

    testPhone('a list that does not load can be tried again, and is read again '
        'on the next visit', (t) async {
      var fail = true;
      final app = await open(
        t,
        linksApp(
          reply: (o) => fail && o.path == '/api/v1/coach/invited_students'
              ? errorReply(404, 'not_found')
              : null,
        ),
        Routes.invite,
      );
      expect(find.text("Couldn't load your invite list."), findsOneWidget);
      fail = false;
      await tapText(t, 'Try again');
      expect(find.text('Marcus Tan'), findsOneWidget);

      int reads() =>
          app.requestsTo('GET', '/api/v1/coach/invited_students').length;
      final before = reads();
      await tapText(t, 'Done');
      app.container.read(routerProvider).push(Routes.invite);
      await t.pumpAndSettle();
      expect(reads(), before + 1);
    });

    testPhone('one removed with the answer lost leaves the list on the next '
        'press', (t) async {
      var removed = false;
      await open(
        t,
        linksApp(
          reply: (o) {
            if (o.method != 'DELETE') return null;
            if (removed) return errorReply(404, 'invite_not_found');
            removed = true;
            return noAnswer(o);
          },
        ),
        Routes.invite,
      );
      await t.tap(find.byTooltip('Remove Marcus Tan'));
      await t.pumpAndSettle();
      expect(find.text('Marcus Tan'), findsOneWidget);
      await t.tap(find.byTooltip('Remove Marcus Tan'));
      await t.pumpAndSettle();
      expect(find.text('Marcus Tan'), findsNothing);
      expect(find.text('test message for invite_not_found'), findsNothing);
    });
  });

  test('start times cover the whole day, every half hour', () {
    expect(linkStartMinutes, hasLength(48));
    expect(clock(linkStartMinutes.first), '12:00 am');
    expect(clock(23 * 60), '11:00 pm');
    expect(clock(linkStartMinutes.last), '11:30 pm');
  });

  test('the rate box reads dollars and shows cents as dollars', () {
    expect(parseRateCents('80'), 8000);
    expect(parseRateCents(' 92.5 '), 9250);
    expect(parseRateCents(r'S$1,000'), 100000);
    expect(parseRateCents(r'$1.04'), 104);
    // Under the lowest rate, which the API knows and the app doesn't.
    expect(parseRateCents('1.03'), 103);
    expect(parseRateCents('0'), isNull);
    expect(parseRateCents('1000.01'), isNull);
    expect(parseRateCents('80.555'), isNull);
    expect(parseRateCents('eighty'), isNull);
    expect(rateBoxText(8000), '80');
    expect(rateBoxText(9250), '92.50');
  });

  test('the models read the documented answers', () {
    final share = LessonLinkInfo.fromJson(
      lessonWithLink()['link'] as Map<String, dynamic>,
    );
    expect(share.share.code, 'K7QM4-XP2RD');
    expect(share.lines, hasLength(2));
    final list = InviteList.fromJson(inviteJson(sent: true));
    expect(list.sentCount, 1);
    expect(list.students.single.sent, isTrue);
    expect(StudentOption.listFromJson(studentsJson).single.forChild, isTrue);
    expect(LinkCheck.fromJson(checkJson()).refusal, isNull);
    expect(LinkCheck.fromJson(checkJson()).usualHourlyRateCents, 8000);
    expect(
      () => LinkCheck.fromJson({...checkJson()}..remove('refusal')),
      throwsFormatException,
    );
  });
}
