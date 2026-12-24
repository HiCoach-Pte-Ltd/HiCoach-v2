import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/home/large_text_test.dart' show testAt;
import '../features/students/students_screen_test.dart' show loadAppFonts;
import '../support/fake_api.dart';

const _words = "Chat isn't working on iPhones. Update HiCoach.";
// As long as staff can write one.
final _long = '${'Chat is off today. ' * 7}Sorry!!';
final _close = find.bySemanticsLabel('Close this line');

/// The app on an iPhone at 2.0.0. [answer] is the server's answer at the
/// start; every page but the sign-in check is refused with [refusal].
TestApp _app(
  ResponseBody Function(RequestOptions) answer, {
  String? token,
  Map<String, dynamic> refusal = const {'code': 'x', 'message': 'No.'},
}) => TestApp(
  token: token,
  appVersion: '2.0.0',
  reply: (o) => switch (o.path) {
    '/api/v1/app_version' => answer(o),
    '/api/v1/me' => jsonReply(200, {'user': userJson()}),
    _ => jsonReply(403, {'error': refusal}),
  },
);

ResponseBody _line(RequestOptions _) =>
    jsonReply(200, {'update_required': false, 'notice': _words});

Future<void> _comeBack(WidgetTester t) async {
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('the line is on top before signing in, is read out, and leaves '
      'the screen usable', (t) async {
    final handle = t.ensureSemantics();
    await _app(_line).pump(t);
    expect(t.getTopLeft(find.text(_words)).dy, lessThan(40));
    expect(
      t.getSemantics(find.text(_words)),
      isSemantics(isLiveRegion: true, label: _words),
    );
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(t.getSize(_close).shortestSide, greaterThanOrEqualTo(44));
    handle.dispose();
  });

  testWidgets('it stays on every screen until it is closed, and closed it '
      'stays away until the next start', (t) async {
    final app = _app(_line, token: 'tok');
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.wallet);
    await t.pumpAndSettle();
    expect(find.text(_words), findsOneWidget);
    await t.tap(_close);
    await t.pumpAndSettle();
    expect(find.text(_words), findsNothing);
    // The screen under it is still the wallet.
    expect(find.text("Couldn't load your wallet."), findsOneWidget);
    await _comeBack(t);
    expect(find.text(_words), findsNothing);

    await t.pumpWidget(const SizedBox());
    await _app(_line).pump(t);
    expect(find.text(_words), findsOneWidget);
  });

  testWidgets('taken down, it goes at the next return; with no signal it '
      'stays', (t) async {
    var answer = _line;
    await _app((o) => answer(o)).pump(t);
    answer = offline;
    await _comeBack(t);
    expect(find.text(_words), findsOneWidget);
    answer = (_) => jsonReply(200, {'update_required': false});
    await _comeBack(t);
    expect(find.text(_words), findsNothing);
  });

  for (final (name, answer)
      in <(String, ResponseBody Function(RequestOptions))>[
        ('no signal', offline),
        ('a server error', (_) => errorReply(500, 'server_error')),
        ('an empty line', (_) => jsonReply(200, {'notice': ' '})),
        ('not words', (_) => jsonReply(200, {'notice': 7})),
      ]) {
    testWidgets('$name: no line, and the app opens', (t) async {
      await _app(answer).pump(t);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(_close, findsNothing);
    });
  }

  testWidgets('a page refused with a sentence for people says it on top', (
    t,
  ) async {
    const words = 'Chat is off for a repair. Use hicoach.app today.';
    final app = _app(
      (_) => jsonReply(200, {'update_required': false}),
      token: 'tok',
      refusal: {'code': 'chat_off', 'message': words, 'on_top': true},
    );
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.messages);
    await t.pumpAndSettle();
    expect(find.text(words), findsOneWidget);
    expect(find.text("Couldn't load your messages."), findsOneWidget);
  });

  testWidgets('any other refusal keeps its words to itself', (t) async {
    final app = _app(
      (_) => jsonReply(200, {'update_required': false}),
      token: 'tok',
    );
    await app.pump(t);
    expect(_close, findsNothing);
    expect(find.text('No.'), findsNothing);
  });

  testAt('The longest line', const Size(320, 480), 2, (t) async {
    expect(_long, hasLength(140));
    await t.runAsync(loadAppFonts);
    await _app(
      (_) => jsonReply(200, {'update_required': false, 'notice': _long}),
    ).pump(t);
    expect(t.takeException(), isNull);
    // Its end can be reached, and most of the screen is left.
    await t.dragFrom(const Offset(100, 60), const Offset(0, -900));
    await t.pumpAndSettle();
    expect(t.getBottomLeft(find.text(_long)).dy, lessThan(130));
    await t.tap(_close);
    await t.pumpAndSettle();
    expect(find.text(_long), findsNothing);
  });
}
