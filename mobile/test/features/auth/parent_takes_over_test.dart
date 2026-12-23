import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';

const _question = {
  'title': "This becomes a parent's account",
  'lines': [
    'The old app says that Tom Lee is under 18.',
    'A parent takes this account over.',
  ],
  'tick': "I'm Tom Lee's parent, and I'm 18 or over",
  'help': {
    'line': 'Is something here not right? HiCoach can help.',
    'label': 'Message HiCoach',
    'url': 'https://wa.me/6500000000',
  },
};

/// One of the old app's students under 18, who has given no name or number
/// either; the parent's answer gets [parent].
TestApp _app({ResponseBody Function(RequestOptions)? parent}) => TestApp(
  token: 'tok',
  reply: (o) => switch ((o.method, o.path)) {
    ('GET', '/api/v1/me') => jsonReply(200, {
      'user': userJson(
        sides: ['student'],
        whatsappNumber: null,
        nameNeeded: true,
        parentQuestion: _question,
      ),
    }),
    ('POST', '/api/v1/me/parent') =>
      parent?.call(o) ??
          jsonReply(200, {
            'user': userJson(sides: ['student'], whatsappNumber: null),
          }),
    _ => errorReply(404, 'not_found'),
  },
);

Future<void> _open(WidgetTester t, TestApp app) async {
  t.view.physicalSize = const Size(390, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await app.pump(t);
}

FilledButton _continue(WidgetTester t) =>
    t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue'));

void main() {
  testWidgets('a parent takes the login over before anything else is asked', (
    t,
  ) async {
    final app = _app();
    await _open(t, app);
    expect(find.text("This becomes a parent's account"), findsOneWidget);
    expect(find.text('A parent takes this account over.'), findsOneWidget);
    // Going elsewhere comes back here.
    app.container.read(routerProvider).go(Routes.studentHome);
    await t.pumpAndSettle();
    expect(find.text("This becomes a parent's account"), findsOneWidget);

    await t.enterText(find.byType(TextField), ' May Lee ');
    await t.pump();
    expect(_continue(t).onPressed, isNull, reason: 'not ticked yet');
    await t.tap(find.text("I'm Tom Lee's parent, and I'm 18 or over"));
    await t.pump();
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '/api/v1/me/parent').single.data, {
      'name': 'May Lee',
      'adult': true,
    });
    // Asked next, as of anyone without a number.
    expect(find.text('Your WhatsApp number'), findsOneWidget);
  });

  testWidgets('a refused name says why; Sign out leaves it unanswered', (
    t,
  ) async {
    final app = _app(
      parent: (_) => jsonReply(422, {
        'error': {
          'code': 'invalid_name',
          'message': 'Type your name, up to 80 characters.',
        },
      }),
    );
    await _open(t, app);
    await t.tap(find.text("I'm Tom Lee's parent, and I'm 18 or over"));
    await t.pump();
    await t.tap(find.text('Continue'));
    await t.pump();
    expect(find.text("Type the parent's name."), findsOneWidget);
    expect(app.requestsTo('POST', '/api/v1/me/parent'), isEmpty);

    await t.enterText(find.byType(TextField), 'May');
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(find.text('Type your name, up to 80 characters.'), findsOneWidget);

    await t.tap(find.text('Sign out'));
    await t.pumpAndSettle();
    expect(find.text('Continue with Google'), findsOneWidget);
  });
}
