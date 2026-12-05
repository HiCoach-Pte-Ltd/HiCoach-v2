import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/app/providers.dart';
import 'package:dio/dio.dart';
import 'package:hi_coach/core/api/api_error.dart';

import '../../support/fake_api.dart';

void main() {
  group('restoring a saved session', () {
    testWidgets('200 signs in and opens Home', (t) async {
      final app = TestApp(
        token: 'saved',
        reply: (_) => jsonReply(200, {'user': userJson()}),
      );
      await app.pump(t);
      expect(find.text('Home'), findsOneWidget);
      final me = app.requestsTo('GET', '/api/v1/me').single;
      expect(me.headers['Authorization'], 'Bearer saved');
    });

    testWidgets('401 clears the token and shows Sign in', (t) async {
      final app = TestApp(
        token: 'stale',
        reply: (_) => errorReply(401, 'unauthorized'),
      );
      await app.pump(t);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(await app.tokens.read(), isNull);
    });

    testWidgets('no connection keeps the token and offers a retry', (t) async {
      var online = false;
      final app = TestApp(
        token: 'saved',
        reply: (o) =>
            online ? jsonReply(200, {'user': userJson()}) : offline(o),
      );
      await app.pump(t);
      expect(find.text("Can't reach HiCoach right now."), findsOneWidget);
      expect(find.text('Continue with Google'), findsNothing);
      expect(await app.tokens.read(), 'saved');

      online = true;
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('a server error also keeps the token', (t) async {
      final app = TestApp(
        token: 'saved',
        reply: (_) => errorReply(500, 'server_error'),
      );
      await app.pump(t);
      expect(find.text('Try again'), findsOneWidget);
      expect(await app.tokens.read(), 'saved');
    });
  });

  testWidgets('expired token returns to sign in', (t) async {
    final app = TestApp(
      token: 'tok',
      reply: (o) => o.path == '/api/v1/me'
          ? jsonReply(200, {'user': userJson()})
          : errorReply(401, 'unauthorized'),
    );
    await app.pump(t);
    expect(find.text('Home'), findsOneWidget);

    // Any authenticated call that now answers 401.
    final call = app.container
        .read(apiClientProvider)
        .get('/api/v1/coach/home')
        .then<Object?>((_) => null, onError: (Object e) => e);
    await t.pumpAndSettle();

    expect(await call, isA<ApiError>());
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Home'), findsNothing);
    expect(await app.tokens.read(), isNull);
    expect(app.container.read(sessionControllerProvider), isA<SignedOut>());
  });

  group('sign out', () {
    testWidgets('from the holding screen calls DELETE and clears the token', (
      t,
    ) async {
      final app = TestApp(
        token: 'tok',
        reply: (o) => o.method == 'DELETE'
            ? ResponseBody.fromString('', 204)
            : jsonReply(200, {'user': userJson(roles: [])}),
      );
      await app.pump(t);
      await t.tap(find.text('Sign out'));
      await t.pumpAndSettle();
      expect(app.requestsTo('DELETE', '/api/v1/session'), hasLength(1));
      expect(await app.tokens.read(), isNull);
      expect(find.text('Continue with Google'), findsOneWidget);
    });

    testWidgets('still signs out when the call fails', (t) async {
      final app = TestApp(
        token: 'tok',
        reply: (o) => o.method == 'DELETE'
            ? offline(o)
            : jsonReply(200, {'user': userJson(roles: [])}),
      );
      await app.pump(t);
      await t.tap(find.text('Sign out'));
      await t.pumpAndSettle();
      expect(await app.tokens.read(), isNull);
      expect(find.text('Continue with Google'), findsOneWidget);
    });
  });
}
