import 'package:flutter_test/flutter_test.dart';

import 'support/fake_api.dart';

void main() {
  testWidgets('a first launch with no saved sign-in shows Sign in', (
    tester,
  ) async {
    final app = TestApp(reply: (_) => errorReply(401, 'unauthorized'));
    await app.pump(tester);

    expect(find.text('HiCoach'), findsWidgets);
    expect(find.text('Your lessons.'), findsOneWidget);
    expect(find.text('All in one place.'), findsOneWidget);
    expect(app.adapter.requests, isEmpty);
  });
}
