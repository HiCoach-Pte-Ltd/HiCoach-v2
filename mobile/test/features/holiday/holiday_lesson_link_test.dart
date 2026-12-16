import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/features/holiday/holiday_change.dart';
import 'package:hi_coach/features/links/new_lesson_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../links/links_test.dart'
    show checkPath, checkJson, pickleballId, twoSportsReply;
import 'holiday_change_screens_test.dart';
import 'holiday_support.dart' show testPhone;

// "Send lesson link" beside each lesson that stays cancelled after a holiday
// is removed (docs/requirements.md, "Removing a coach holiday", 7 Dec 2026).

const _farrerPark = 'f0a1b2c3-d4e5-4f60-8a7b-9c0d1e2f3a4b';

/// Marcus's one-off Pickleball lesson, Sat 26 Dec at 9:00 am for 90 minutes
/// at Farrer Park, court 3: it stays cancelled, with its link.
Map<String, dynamic> marcus({bool withLink = true}) => {
  'id': 'a7c1e9d2-3b4f-4a60-9d8e-1f2a3b4c5d6e',
  'starts_at': '2026-12-26T09:00:00+08:00',
  'ends_at': '2026-12-26T10:30:00+08:00',
  'learner_name': 'Marcus Tan',
  'payer_name': null,
  'location_name': 'Farrer Park Tennis Centre',
  'private_note': null,
  'status': 'cancelled',
  'late_cancellation': false,
  'series': null,
  'reschedule': null,
  'link': withLink
      ? {
          'learner_id': 'l-marcus',
          'payer_id': 'p-marcus',
          'sport_id': pickleballId,
          'place_id': _farrerPark,
          'location_detail': 'Court 3',
        }
      : null,
};

/// Ravi's lesson on Sun 27 Dec at 4:00 pm, which stays cancelled too.
Map<String, dynamic> ravi() => {
  ...marcus(),
  'id': 'b8d2fa03-4c5a-4b71-8e9f-2a3b4c5d6e7f',
  'starts_at': '2026-12-27T16:00:00+08:00',
  'ends_at': '2026-12-27T17:00:00+08:00',
  'learner_name': 'Ravi Nair',
  'location_name': 'Condo court, Bukit Timah',
  'link': {
    'learner_id': 'l-ravi',
    'payer_id': 'p-ravi',
    'sport_id': pickleballId,
    'place_id': null,
    'location_detail': null,
  },
};

/// Removed, with [staying] staying cancelled.
Map<String, dynamic> removedWith(List<Map<String, dynamic>> staying) =>
    removedBody()
      ..['staying'] = staying
      ..['staying_line'] = staying.isEmpty
          ? null
          : '${staying.length} lesson${staying.length == 1 ? '' : 's'} '
                'stay${staying.length == 1 ? 's' : ''} cancelled.';

const _marcusOption = {
  'learner_id': 'l-marcus',
  'payer_id': 'p-marcus',
  'name': 'Marcus Tan',
  'learner_name': 'Marcus Tan',
  'learner_age': null,
  'line': null,
  'for_child': false,
};

/// Removes the Christmas holiday, answered with [staying] staying cancelled,
/// for a coach of Tennis and Pickleball with Marcus among their students.
Future<TestApp> removeWith(
  WidgetTester t,
  List<Map<String, dynamic>> staying,
) async {
  final app = changeApp(
    deleteReply: (_) => jsonReply(200, removedWith(staying)),
    reply: (o) {
      if (o.method == 'GET' && o.path == '/api/v1/coach/students') {
        return jsonReply(200, {
          'students': [_marcusOption],
        });
      }
      if (o.path == '/api/v1/coach/lesson_links/next_free') {
        return jsonReply(200, {'starts_at': '2026-12-14T08:00:00+08:00'});
      }
      return twoSportsReply(o);
    },
  );
  await openHoliday(t, app);
  await t.tap(removeOnList());
  await t.pumpAndSettle();
  await t.ensureVisible(removeButton());
  await t.tap(removeButton());
  await t.pumpAndSettle();
  expect(find.text('Holiday removed'), findsOneWidget);
  return app;
}

Finder sendLink() => find.widgetWithText(OutlinedButton, 'Send lesson link');

void main() {
  test('a lesson that stays cancelled carries its link, or none', () {
    final s = StayingLesson.fromJson(marcus());
    expect(s.link!.learnerId, 'l-marcus');
    expect(s.link!.prefill.placeName, 'Farrer Park Tennis Centre');
    expect(s.link!.prefill.minutes, 90);
    expect(StayingLesson.fromJson(marcus(withLink: false)).link, isNull);
    expect(StayingLesson.fromJson(marcus()..remove('link')).link, isNull);
  });

  testPhone('the button shows only beside the lesson that stays cancelled', (
    t,
  ) async {
    await removeWith(t, [marcus()]);
    // Sarah's and Chloe's lessons are back on; only Marcus's stays off.
    expect(find.text('Back on'), findsOneWidget);
    expect(find.text('Stays cancelled'), findsOneWidget);
    expect(sendLink(), findsOneWidget);
    expect(
      t.getTopLeft(sendLink()).dy,
      greaterThan(t.getTopLeft(find.text('Marcus Tan')).dy),
    );
    expect(
      find.bySemanticsLabel(
        'Send Marcus a lesson link for Sat 26 Dec, 9:00 am',
      ),
      findsOneWidget,
    );
    expect(t.getSize(sendLink()).height, greaterThanOrEqualTo(44));
  });

  testPhone('two lessons stay cancelled: a button beside each', (t) async {
    await removeWith(t, [marcus(), ravi()]);
    expect(sendLink(), findsNWidgets(2));
    expect(
      find.bySemanticsLabel('Send Ravi a lesson link for Sun 27 Dec, 4:00 pm'),
      findsOneWidget,
    );
  });

  testPhone('two lessons on one day for one student: the labels differ', (
    t,
  ) async {
    await removeWith(t, [
      marcus(),
      marcus()
        ..['id'] = 'c9e3ab14-5d6b-4c82-9fa0-3b4c5d6e7f80'
        ..['starts_at'] = '2026-12-26T15:00:00+08:00'
        ..['ends_at'] = '2026-12-26T16:30:00+08:00',
    ]);
    expect(sendLink(), findsNWidgets(2));
    expect(
      find.bySemanticsLabel(
        'Send Marcus a lesson link for Sat 26 Dec, 9:00 am',
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        'Send Marcus a lesson link for Sat 26 Dec, 3:00 pm',
      ),
      findsOneWidget,
    );
  });

  testPhone('tapping it opens New lesson filled in, and sends nothing', (
    t,
  ) async {
    final app = await removeWith(t, [marcus()]);
    await t.ensureVisible(sendLink());
    await t.tap(sendLink());
    await t.pumpAndSettle();

    expect(find.byType(NewLessonScreen), findsOneWidget);
    expect(find.text('Marcus Tan'), findsOneWidget);
    expect(find.text('Change'), findsOneWidget);
    expect(find.text('Sat 26 Dec'), findsOneWidget);
    expect(find.text('9:00 am'), findsWidgets);
    expect(find.text('1 hr 30 min'), findsOneWidget);
    expect(find.text('9:00 am to 10:30 am'), findsOneWidget);
    expect(find.text('Farrer Park Tennis Centre'), findsOneWidget);
    expect(find.text('Court 3'), findsOneWidget);
    // The price is the API's, checked for this sport, place and time.
    final check = app.requestsTo('GET', checkPath).last.queryParameters;
    expect(check['starts_at'], '2026-12-26T09:00:00+08:00');
    expect(check['duration_minutes'], '90');
    expect(check['sport_id'], pickleballId);
    expect(check['place_id'], _farrerPark);
    expect(find.text(checkJson()['price'] as String), findsWidgets);
    expect(app.requestsTo('POST', '/api/v1/coach/lesson_links'), isEmpty);

    // Back returns to the done screen.
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Holiday removed'), findsOneWidget);
  });

  testPhone('a lesson already started keeps the next free time instead', (
    t,
  ) async {
    final app = await removeWith(t, [
      marcus()
        ..['starts_at'] = '2026-12-12T08:00:00+08:00'
        ..['ends_at'] = '2026-12-12T09:30:00+08:00',
    ]);
    await t.ensureVisible(sendLink());
    await t.tap(sendLink());
    await t.pumpAndSettle();
    expect(find.text('Marcus Tan'), findsOneWidget);
    expect(find.text('1 hr 30 min'), findsOneWidget);
    expect(
      app.requestsTo('GET', checkPath).last.queryParameters['starts_at'],
      '2026-12-14T08:00:00+08:00',
    );
  });

  testPhone('no button when nothing stays cancelled', (t) async {
    await removeWith(t, []);
    expect(find.text('Stays cancelled'), findsNothing);
    expect(sendLink(), findsNothing);
  });

  testPhone('a lesson with no link stays listed, with no button', (t) async {
    await removeWith(t, [marcus(withLink: false)]);
    expect(find.text('Stays cancelled'), findsOneWidget);
    expect(find.text('Marcus Tan'), findsOneWidget);
    expect(sendLink(), findsNothing);
  });

  testPhone('at twice the text size the done screen still fits', (t) async {
    await removeWith(t, [marcus(), ravi()]);
    // Set once on the done screen: Home and Schedule on the way there have
    // overflows of their own at this size.
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    expect(sendLink(), findsNWidgets(2));
    expect(t.takeException(), isNull);
    await t.ensureVisible(sendLink().last);
    await t.pumpAndSettle();
    expect(t.getSize(sendLink().last).height, greaterThanOrEqualTo(44));
  });
}
