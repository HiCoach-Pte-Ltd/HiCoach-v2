import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';

import '../../support/fake_api.dart';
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

    await t.tap(find.text(r'S$60 each, the rate for 2'));
    await t.pumpAndSettle();
    final sent = app.requestsTo(
      'POST',
      '/api/v1/coach/group_classes/$classId/late_cancels/place-1',
    );
    expect(sent.single.data, {'counts': false});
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
