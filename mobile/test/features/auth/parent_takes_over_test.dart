import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/widgets/hc_text_field.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';

const _question = {
  'title': "This becomes a parent's account",
  'lines': [
    'The old app says that Tom Lee is under 18.',
    'A parent takes this account over.',
  ],
  'email': "The parent's own, not the child's.",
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
  ResponseBody Function(RequestOptions)? code,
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
    ('POST', '/api/v1/me/parent/code') =>
      code?.call(o) ??
          jsonReply(202, {
            'sent_to': 'may@example.sg',
            'code_digits': 8,
            'code_lasts_minutes': 15,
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

Finder _field(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(HcTextField)),
  matching: find.byType(TextField),
);

Future<void> _askForCode(WidgetTester t) async {
  await t.enterText(_field("Parent's email"), ' may@example.sg ');
  await t.pump();
  await t.tap(find.text('Email me a code'));
  await t.pumpAndSettle();
}

Future<void> _fillIn(WidgetTester t, {String name = ' May Lee '}) async {
  await t.enterText(_field('Code from the email'), '12345678');
  await t.enterText(_field("Parent's name"), name);
  await t.enterText(_field('New password'), 'tennis-on-sunday');
  await t.tap(find.text("I'm Tom Lee's parent, and I'm 18 or over"));
  await t.pump();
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

    expect(find.text("The parent's own, not the child's."), findsOneWidget);
    expect(find.text("Parent's name"), findsNothing);
    await _askForCode(t);
    expect(app.requestsTo('POST', '/api/v1/me/parent/code').single.data, {
      'email': 'may@example.sg',
    });
    expect(
      find.text(
        'HiCoach emails a code to may@example.sg. Each code lasts 15 minutes.',
      ),
      findsOneWidget,
    );
    expect(_continue(t).onPressed, isNull, reason: 'not ticked yet');
    expect(find.text('Tick the box above to continue.'), findsOneWidget);
    await _fillIn(t);
    expect(find.text('Tick the box above to continue.'), findsNothing);
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '/api/v1/me/parent').single.data, {
      'email': 'may@example.sg',
      'code': '12345678',
      'name': 'May Lee',
      'adult': true,
      'password': 'tennis-on-sunday',
    });
    // Signed out, and told how to go on.
    expect(find.text("This is May Lee's account now."), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(await app.tokens.read(), isNull);
  });

  testWidgets('an email that is taken goes back to the email, with why', (
    t,
  ) async {
    final app = _app(parent: (_) => errorReply(422, 'email_taken'));
    await _open(t, app);
    await _askForCode(t);
    await _fillIn(t);
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(find.text('test message for email_taken'), findsOneWidget);
    expect(find.text('Email me a code'), findsOneWidget);
    expect(find.text('Code from the email'), findsNothing);
  });

  testWidgets('any other refusal says why', (t) async {
    final app = _app(parent: (_) => errorReply(422, 'refused'));
    await _open(t, app);
    await _askForCode(t);
    await _fillIn(t);
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(find.text('test message for refused'), findsOneWidget);
  });

  testWidgets('a wrong code says so; a new one or another email can be had', (
    t,
  ) async {
    final app = _app(parent: (_) => errorReply(422, 'invalid_code'));
    await _open(t, app);
    await _askForCode(t);
    await _fillIn(t);
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(find.text('test message for invalid_code'), findsOneWidget);

    await t.tap(find.text('Send a new code'));
    await t.pumpAndSettle();
    expect(find.text('test message for invalid_code'), findsNothing);
    expect(
      find.text('Asked for a new code. It replaces the one before.'),
      findsOneWidget,
    );
    expect(app.requestsTo('POST', '/api/v1/me/parent/code').last.data, {
      'email': 'may@example.sg',
    });

    await t.tap(find.text('Use another email'));
    await t.pumpAndSettle();
    expect(find.text('Email me a code'), findsOneWidget);
  });

  testWidgets('an email the API refuses says why', (t) async {
    final app = _app(code: (_) => errorReply(422, 'invalid_email'));
    await _open(t, app);
    await _askForCode(t);
    expect(find.text('test message for invalid_email'), findsOneWidget);
    expect(find.text('Code from the email'), findsNothing);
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
    await _askForCode(t);
    await _fillIn(t, name: ' ');
    await t.tap(find.text('Continue'));
    await t.pump();
    expect(find.text("Type the parent's name."), findsOneWidget);
    expect(app.requestsTo('POST', '/api/v1/me/parent'), isEmpty);

    await t.enterText(_field("Parent's name"), 'May');
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(find.text('Type your name, up to 80 characters.'), findsOneWidget);

    await t.tap(find.text('Sign out'));
    await t.pumpAndSettle();
    expect(find.text('Continue with Google'), findsOneWidget);
  });
}
