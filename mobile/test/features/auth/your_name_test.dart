import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:material_ui/material_ui.dart' show Size, TextField, ValueKey;

import '../../support/fake_api.dart';
import '../../support/page_band.dart';

/// Sat 12 Dec 2026, 8:45 am Singapore time, as an instant.
final _saturdayMorning = DateTime.utc(2026, 12, 12, 0, 45);

/// A coach moved from the old app without a name or a WhatsApp number;
/// PATCH answers [patch].
TestApp nameApp({ResponseBody Function(RequestOptions)? patch}) => TestApp(
  token: 'tok',
  now: _saturdayMorning,
  reply: (o) => switch ((o.method, o.path)) {
    ('GET', '/api/v1/me') => jsonReply(200, {
      'user': userJson(whatsappNumber: null, nameNeeded: true),
    }),
    ('PATCH', '/api/v1/me') =>
      patch?.call(o) ??
          jsonReply(200, {'user': userJson(whatsappNumber: null)}),
    _ => errorReply(404, 'not_found'),
  },
);

void testPhone(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await body(t);
  });
}

void main() {
  testPhone('a moved login without a name gives one first, then its number', (
    t,
  ) async {
    final app = nameApp();
    await app.pump(t);
    expectPageBand('Your name');
    expectSignUpLogo(t);
    expect(find.textContaining('have your name yet'), findsOneWidget);
    // Going elsewhere comes back here.
    app.container.read(routerProvider).go(Routes.schedule);
    await t.pumpAndSettle();
    expect(find.text('Your name'), findsOneWidget);

    await t.enterText(find.byType(TextField), ' Mei Tan ');
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(app.requestsTo('PATCH', '/api/v1/me').single.data, {
      'name': 'Mei Tan',
    });
    expect(find.text('Your name'), findsNothing);
    expect(find.text('Your WhatsApp number'), findsOneWidget);
  });

  testPhone('a coach who has a number already goes on to Home', (t) async {
    final app = TestApp(
      token: 'tok',
      now: _saturdayMorning,
      reply: (o) => switch ((o.method, o.path)) {
        ('GET', '/api/v1/me') => jsonReply(200, {
          'user': userJson(nameNeeded: true),
        }),
        ('PATCH', '/api/v1/me') => jsonReply(200, {'user': userJson()}),
        _ => errorReply(404, 'not_found'),
      },
    );
    await app.pump(t);
    await t.enterText(find.byType(TextField), 'Mei Tan');
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(find.text('Your name'), findsNothing);
    expect(app.container.read(routerProvider).state.uri.path, Routes.home);
  });

  testPhone('nothing typed is not sent; a refusal shows the message', (
    t,
  ) async {
    final app = nameApp(
      patch: (_) => jsonReply(422, {
        'error': {
          'code': 'invalid_name',
          'message': 'Type your name, up to 80 characters.',
        },
      }),
    );
    await app.pump(t);
    await t.tap(find.text('Continue'));
    await t.pump();
    expect(find.text('Type your name.'), findsOneWidget);
    expect(app.requestsTo('PATCH', '/api/v1/me'), isEmpty);

    await t.enterText(find.byType(TextField), 'Mei');
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(find.text('Type your name, up to 80 characters.'), findsOneWidget);
    expect(find.text('Your name'), findsOneWidget);
  });

  testPhone('Sign out leaves without a name', (t) async {
    final app = nameApp();
    await app.pump(t);
    await t.tap(find.text('Sign out'));
    await t.pumpAndSettle();
    expect(find.text('Your name'), findsNothing);
    expect(app.requestsTo('PATCH', '/api/v1/me'), isEmpty);
  });

  testPhone('Settings\' "Your name" changes it and goes back', (t) async {
    var name = 'Mei Tan';
    final app = TestApp(
      token: 'tok',
      now: _saturdayMorning,
      reply: (o) => switch ((o.method, o.path)) {
        ('GET', '/api/v1/me') => jsonReply(200, {'user': userJson()}),
        ('PATCH', '/api/v1/me') => jsonReply(200, {
          'user': {...userJson(), 'name': name = (o.data as Map)['name']},
        }),
        _ => errorReply(404, 'not_found'),
      },
    );
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.settings);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('settings-name')));
    await t.pumpAndSettle();
    expect(find.textContaining('have your name yet'), findsNothing);
    expect(find.textContaining('booking page stays the same'), findsOneWidget);
    // The box starts with the name kept.
    final box = t.widget<TextField>(find.byType(TextField));
    expect(box.controller!.text, userJson()['name']);

    await t.enterText(find.byType(TextField), 'Mei Lin Tan');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(name, 'Mei Lin Tan');
    expect(app.container.read(routerProvider).state.uri.path, Routes.settings);
    expect(find.text('Mei Lin Tan'), findsWidgets);
    expect(find.text('Name saved.'), findsWidgets);
  });
}
