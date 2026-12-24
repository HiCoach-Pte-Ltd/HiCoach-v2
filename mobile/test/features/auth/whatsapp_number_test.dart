import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/features/auth/whatsapp_number_screen.dart';
import 'package:material_ui/material_ui.dart'
    show FilledButton, Size, SizedBox, TextField, ValueKey;

import '../../support/fake_api.dart';
import '../../support/page_band.dart';
import '../../support/parse_example.dart';

/// Sat 12 Dec 2026, 8:45 am Singapore time, as an instant.
final _saturdayMorning = DateTime.utc(2026, 12, 12, 0, 45);

/// A coach whose login has [number]; PATCH answers [patch].
TestApp numberApp({
  String? number,
  List<String> sides = const ['coach'],
  ResponseBody Function(RequestOptions)? patch,
}) => TestApp(
  token: 'tok',
  now: _saturdayMorning,
  reply: (o) => switch ((o.method, o.path)) {
    ('GET', '/api/v1/me') => jsonReply(200, {
      'user': userJson(sides: sides, whatsappNumber: number),
    }),
    ('PATCH', '/api/v1/me') =>
      patch?.call(o) ??
          jsonReply(200, {'user': userJson(whatsappNumber: '+6587654321')}),
    ('GET', '/api/v1/coach/home') => jsonReply(200, readExample('coach_home')),
    ('GET', '/api/v1/coach/requests') => jsonReply(200, {
      'requests': <Object?>[],
    }),
    ('GET', '/api/v1/coach/settings') => jsonReply(
      200,
      readExample('coach_settings'),
    ),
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
  test('a Singapore number reads in two groups', () {
    expect(whatsappNumberLabel('+6591234567'), '+65 9123 4567');
    expect(whatsappNumberLabel('+60123456789'), '+60123456789');
  });

  testPhone('a login without a number is asked for it before anything else', (
    t,
  ) async {
    final app = numberApp();
    await app.pump(t);
    expectPageBand('Your WhatsApp number');
    expectSignUpLogo(t);
    expect(
      find.textContaining(
        'Only students with a lesson, a lesson link or a chat with you, and '
        "HiCoach, can see it. It isn't on your booking page.",
      ),
      findsOneWidget,
    );
    expect(app.requestsTo('GET', '/api/v1/coach/home'), isEmpty);
    // Going elsewhere comes back here.
    app.container.read(routerProvider).go(Routes.schedule);
    await t.pumpAndSettle();
    expect(find.text('Your WhatsApp number'), findsOneWidget);

    await t.enterText(find.byType(TextField), ' 8765 4321 ');
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(app.requestsTo('PATCH', '/api/v1/me').single.data, {
      'whatsapp_number': '8765 4321',
    });
    // Saved: on to Home.
    expect(find.text('Your WhatsApp number'), findsNothing);
    expect(find.text('Morning, Daniel'), findsOneWidget);
  });

  testPhone('says who sees the number, to a student and to someone new', (
    t,
  ) async {
    await numberApp(sides: ['student']).pump(t);
    expect(find.textContaining('Your coach uses it'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await numberApp(sides: []).pump(t);
    expect(
      find.textContaining(
        'Only people you have a lesson, a lesson link or a chat with, and '
        'HiCoach, can see it.',
      ),
      findsOneWidget,
    );
  });

  testPhone('nothing typed is not sent; a refusal shows the message', (
    t,
  ) async {
    final app = numberApp(patch: (_) => errorReply(422, 'invalid_number'));
    await app.pump(t);
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(find.text('Type your WhatsApp number.'), findsOneWidget);
    expect(app.requestsTo('PATCH', '/api/v1/me'), isEmpty);

    await t.enterText(find.byType(TextField), '123');
    await t.pump();
    expect(find.text('Type your WhatsApp number.'), findsNothing);
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(find.text('test message for invalid_number'), findsOneWidget);
    expect(find.text('Your WhatsApp number'), findsOneWidget);
  });

  testPhone('no answer says to try again: there is nowhere to check yet', (
    t,
  ) async {
    final app = numberApp(patch: noAnswer);
    await app.pump(t);
    await t.enterText(find.byType(TextField), '9123 4567');
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(
      find.text(
        'Could not reach HiCoach. Check your connection and try again.',
      ),
      findsOneWidget,
    );
  });

  testPhone('Settings shows the number and changes it', (t) async {
    final app = numberApp(number: '+6591234567');
    await app.pump(t);
    await t.tap(find.byKey(const ValueKey('home-profile')));
    await t.pumpAndSettle();
    expect(find.text('+65 9123 4567'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('settings-number')));
    await t.pumpAndSettle();
    expect(
      t.widget<TextField>(find.byType(TextField)).controller!.text,
      '+65 9123 4567',
    );
    await t.enterText(find.byType(TextField), '87654321');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(app.requestsTo('PATCH', '/api/v1/me').single.data, {
      'whatsapp_number': '87654321',
    });
    // Back on Settings with the new number.
    expect(find.text('+65 8765 4321'), findsOneWidget);
    expect(find.text('WhatsApp number saved.'), findsWidgets);
  });

  // Seen on Android, 23 Dec 2026: the hint touched Continue.
  testWidgets('with the keyboard up the hint keeps clear of Continue', (
    t,
  ) async {
    t.view.physicalSize = const Size(393, 851);
    t.view.devicePixelRatio = 1;
    t.view.viewInsets = const FakeViewPadding(bottom: 320);
    addTearDown(t.view.reset);
    await numberApp().pump(t);
    final hint = t.getBottomLeft(find.textContaining('like +60')).dy;
    expect(
      t.getTopLeft(find.widgetWithText(FilledButton, 'Continue')).dy - hint,
      greaterThanOrEqualTo(24),
    );
  });
}
