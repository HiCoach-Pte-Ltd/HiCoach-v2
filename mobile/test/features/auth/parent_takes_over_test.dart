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
  'new_password': "8 characters or more. The old one stops working.",
  'tick': "I'm Tom Lee's parent, and I'm 18 or over",
  'help': {
    'line': 'Is something here not right? HiCoach can help.',
    'label': 'Message HiCoach',
    'url': 'https://wa.me/6500000000',
  },
};

/// One of the old app's students under 18, who has given no name or number
/// either; the parent's answer gets [parent].
TestApp _app({
  ResponseBody Function(RequestOptions)? parent,
  Map<String, dynamic> question = _question,
}) => TestApp(
  token: 'tok',
  reply: (o) => switch ((o.method, o.path)) {
    ('GET', '/api/v1/me') => jsonReply(200, {
      'user': userJson(
        sides: ['student'],
        whatsappNumber: null,
        nameNeeded: true,
        parentQuestion: question,
      ),
    }),
    ('POST', '/api/v1/me/parent') =>
      parent?.call(o) ??
          jsonReply(200, {
            'user': userJson(sides: ['student'], whatsappNumber: null),
            'notice': "This is May Lee's account now.",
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
  // The coach's menu, with Wallet and New lesson, stood beside it.
  testWidgets('there is no menu beside it on a computer', (t) async {
    await _open(t, _app());
    t.view.physicalSize = const Size(1280, 900);
    await t.pumpAndSettle();
    expect(find.text("This becomes a parent's account"), findsOneWidget);
    expect(find.byKey(const ValueKey('side-menu-0')), findsNothing);
  });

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

    await t.enterText(find.byType(TextField).first, ' May Lee ');
    await t.enterText(find.byType(TextField).last, 'tennis-on-sunday');
    await t.pump();
    expect(_continue(t).onPressed, isNull, reason: 'not ticked yet');
    expect(find.text('Tick the box above to continue.'), findsOneWidget);
    await t.tap(find.text("I'm Tom Lee's parent, and I'm 18 or over"));
    await t.pump();
    expect(find.text('Tick the box above to continue.'), findsNothing);
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '/api/v1/me/parent').single.data, {
      'name': 'May Lee',
      'adult': true,
      'password': 'tennis-on-sunday',
    });
    // Signed out, and told how to go on.
    expect(find.text("This is May Lee's account now."), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(await app.tokens.read(), isNull);
  });

  testWidgets('a login with no password is asked for none', (t) async {
    final app = _app(question: {..._question, 'new_password': null});
    await _open(t, app);
    expect(find.text('New password'), findsNothing);
    await t.enterText(find.byType(TextField), 'May Lee');
    await t.tap(find.text("I'm Tom Lee's parent, and I'm 18 or over"));
    await t.pump();
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '/api/v1/me/parent').single.data, {
      'name': 'May Lee',
      'adult': true,
    });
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

    await t.enterText(find.byType(TextField).first, 'May');
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(find.text('Type your name, up to 80 characters.'), findsOneWidget);

    await t.tap(find.text('Sign out'));
    await t.pumpAndSettle();
    expect(find.text('Continue with Google'), findsOneWidget);
  });
}
