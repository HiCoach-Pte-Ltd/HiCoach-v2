import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';

import '../../support/fake_api.dart';
import '../../support/read_aloud.dart';
import '../links/group_class_test.dart' show classExample, classId, lateCancel;
import 'schedule_support.dart';

/// The requests, with Priya's late cancel in them. [others]: how many of the
/// example's requests are listed too.
Map<String, dynamic> requests({int others = 0}) {
  final body = example('coach_requests');
  return body
    ..['requests'] = (body['requests'] as List).take(others).toList()
    ..['late_class_cancels'] = [
      {
        ...lateCancel,
        'learner_photo_url': null,
        'group_class': {
          'id': classId,
          'title': "Beginners' clinic",
          'starts_at': '2026-12-16T08:00:00+08:00',
          'ends_at': '2026-12-16T09:00:00+08:00',
          'location_name': 'Kallang Tennis Centre',
        },
      },
    ];
}

void main() {
  testPhone('a class cancelled late is asked about in the requests', (t) async {
    final app = scheduleApp(
      requests: requests(),
      answerReply: (o) => jsonReply(200, classExample()),
    );
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.scheduleRequests);
    await t.pumpAndSettle();
    expect(find.text('Priya Lim'), findsOneWidget);
    expect(find.text('Cancelled late'), findsOneWidget);
    expect(find.text("Beginners' clinic"), findsOneWidget);
    expect(find.text(r'Priya cancelled late and pays S$50.'), findsOneWidget);
    expect(find.text('What do the other 2 students pay?'), findsOneWidget);
    expect(find.text('Accept'), findsNothing);
    final semantics = t.ensureSemantics();
    await t.pump();
    final heard = readAloud(t);
    expect(heard, contains(r'S$60 each, the rate for 2, Priya Lim, button'));
    expect(heard, contains('Cancelled late, Priya Lim, heading, button'));
    expect(heard, isNot(contains('Cancelled late')));
    expect(heard, isNot(contains(startsWith('Priya Lim'))));
    semantics.dispose();

    await t.tap(find.text(r'S$60 each, the rate for 2'));
    await t.pumpAndSettle();
    final sent = app.requestsTo(
      'POST',
      '/api/v1/coach/group_classes/$classId/late_cancels/place-1',
    );
    expect(sent.single.data, {'counts': false, 'shown': '2-5000-6000'});
    expect(find.text('Saved.'), findsOneWidget);
  });

  testPhone('it waits beside the other requests', (t) async {
    final app = scheduleApp(requests: requests(others: 1));
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.scheduleRequests);
    await t.pumpAndSettle();
    expect(find.text('Priya Lim'), findsOneWidget);
    expect(find.text('James Wu'), findsOneWidget);
    expect(find.text('Accept'), findsOneWidget);
  });

  testPhone('the answer tapped says Sending, and no other', (t) async {
    final reply = Completer<ResponseBody>();
    final app = scheduleApp(
      requests: requests(),
      answerReply: (_) => reply.future,
    );
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.scheduleRequests);
    await t.pumpAndSettle();
    final others = lateCancel['choices'] as List;
    await t.tap(find.text(r'S$60 each, the rate for 2'));
    await t.pump();
    expect(find.text('Sending…'), findsOneWidget);
    expect(find.text(r'S$60 each, the rate for 2'), findsNothing);
    for (final choice in others.cast<Map>()) {
      if (choice['counts'] == false) continue;
      expect(find.text(choice['label'] as String), findsOneWidget);
    }
    await t.tap(find.text('Sending…'));
    await t.pump(const Duration(milliseconds: 100));
    expect(app.adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    // Refused: the answers are back.
    reply.complete(errorReply(409, 'late_cancel_answered'));
    await t.pumpAndSettle();
    expect(find.text('Sending…'), findsNothing);
    expect(find.text(r'S$60 each, the rate for 2'), findsOneWidget);
  });

  testPhone('a backend from before late cancels still lists requests', (
    t,
  ) async {
    final app = scheduleApp(
      requests: example('coach_requests')..remove('late_class_cancels'),
    );
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.scheduleRequests);
    await t.pumpAndSettle();
    expect(find.text('James Wu'), findsOneWidget);
  });
}
