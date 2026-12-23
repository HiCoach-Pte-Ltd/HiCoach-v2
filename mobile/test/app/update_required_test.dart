import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/core/widgets/phone_frame.dart';
import 'package:material_ui/material_ui.dart';

import '../features/home/large_text_test.dart' show testAt;
import '../features/students/students_screen_test.dart' show loadAppFonts;
import '../support/fake_api.dart';
import '../support/parse_example.dart';

const _path = '/api/v1/app_version';
const _title = 'Update HiCoach';
final _line = updateRequiredJson['line'] as String;

/// What the server says to an iPhone app that is too old
/// (docs/api/examples/app_version.json).
Map<String, dynamic> get updateRequiredJson =>
    readExample('app_version')! as Map<String, dynamic>;

/// Records the links opened outside the app; [opens] false is a phone where
/// nothing opens them.
class _Store implements Sharing {
  _Store({this.opens = true});

  final bool opens;
  final opened = <Uri>[];

  @override
  dynamic noSuchMethod(Invocation _) => throw UnimplementedError();

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return opens;
  }
}

/// The app at version 2.0.0, with [check] answering the update check. Signed
/// out unless [token] is given; a signed-in coach's Home fails to load, which
/// is enough to tell the app from the "Update required" screen.
TestApp updateApp(
  ResponseBody Function(RequestOptions) check, {
  String? token,
  bool android = false,
  bool web = false,
  String? version = '2.0.0',
  Sharing? store,
}) => TestApp(
  token: token,
  android: android,
  web: web,
  appVersion: version,
  overrides: [if (store != null) sharingProvider.overrideWithValue(store)],
  reply: (o) => switch (o.path) {
    _path => check(o),
    '/api/v1/me' => jsonReply(200, {'user': userJson()}),
    _ => errorReply(404, 'not_found'),
  },
);

void main() {
  testWidgets('an app that is too old shows the server\'s words and nothing '
      'else', (t) async {
    final handle = t.ensureSemantics();
    final app = updateApp((_) => jsonReply(200, updateRequiredJson));
    await app.pump(t);
    expect(find.text(_title), findsOneWidget);
    expect(find.text(_line), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, 'Update on the App Store'),
      findsOneWidget,
    );
    // Sign-in is gone, and nothing else can be tapped.
    expect(find.text('Continue with Google'), findsNothing);
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.byType(OutlinedButton), findsNothing);
    expect(find.byType(TextButton), findsNothing);
    expect(find.byType(IconButton), findsNothing);
    // A screen reader hears the title as a heading and the button by name.
    expect(
      t.getSemantics(find.text(_title)),
      isSemantics(isHeader: true, label: _title),
    );
    expect(
      find.semantics.byPredicate(
        (n) =>
            n.label == 'Update on the App Store' && n.flagsCollection.isButton,
      ),
      findsOne,
    );
    // It asked with this phone's platform and version name.
    final asked = app.requestsTo('GET', _path).single;
    expect(asked.queryParameters, {'platform': 'ios', 'version': '2.0.0'});
    handle.dispose();
  });

  testWidgets('the button opens the store link the server sent', (t) async {
    final store = _Store();
    await updateApp(
      (_) => jsonReply(200, updateRequiredJson),
      store: store,
    ).pump(t);
    await t.tap(find.text('Update on the App Store'));
    await t.pumpAndSettle();
    expect(store.opened, [
      Uri.parse('https://apps.apple.com/sg/app/hicoach/id6743620828'),
    ]);
    // The screen stays: coming back without updating changes nothing.
    expect(find.text(_title), findsOneWidget);
    expect(find.textContaining("Couldn't open"), findsNothing);
  });

  testWidgets('an Android phone asks as Android and shows what it is sent', (
    t,
  ) async {
    final store = _Store();
    final app = updateApp(
      (_) => jsonReply(200, {
        ...updateRequiredJson,
        'button_label': 'Update on Google Play',
        'store_url':
            'https://play.google.com/store/apps/details?id=com.app.hiCoach',
      }),
      android: true,
      store: store,
    );
    await app.pump(t);
    expect(app.requestsTo('GET', _path).single.queryParameters, {
      'platform': 'android',
      'version': '2.0.0',
    });
    await t.tap(find.text('Update on Google Play'));
    await t.pumpAndSettle();
    expect(store.opened.single.host, 'play.google.com');
  });

  testWidgets('a signed-in app is covered too', (t) async {
    await updateApp(
      (_) => jsonReply(200, updateRequiredJson),
      token: 'tok',
    ).pump(t);
    expect(find.text(_title), findsOneWidget);
    expect(find.text('Home'), findsNothing);
  });

  testWidgets('a phone that can\'t open the store says what to do', (t) async {
    final handle = t.ensureSemantics();
    await updateApp(
      (_) => jsonReply(200, updateRequiredJson),
      store: _Store(opens: false),
    ).pump(t);
    await t.tap(find.text('Update on the App Store'));
    await t.pumpAndSettle();
    const words =
        "Couldn't open the store. Search for HiCoach in your phone's app "
        'store.';
    expect(find.text(words), findsOneWidget);
    expect(
      t.getSemantics(find.text(words)),
      isSemantics(isLiveRegion: true, label: words),
    );
    handle.dispose();
  });

  testWidgets('no update required: the app opens as usual', (t) async {
    final app = updateApp((_) => jsonReply(200, {'update_required': false}));
    await app.pump(t);
    expect(app.requestsTo('GET', _path), hasLength(1));
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text(_title), findsNothing);
  });

  for (final (name, check) in <(String, ResponseBody Function(RequestOptions))>[
    ('no signal', offline),
    ('a server error', (_) => errorReply(500, 'server_error')),
    ('an answer the app can\'t read', (_) => jsonReply(200, ['update'])),
    (
      'an answer without its words',
      (_) => jsonReply(200, {'update_required': true}),
    ),
  ]) {
    testWidgets('$name: the app opens as usual', (t) async {
      final app = updateApp(check);
      await app.pump(t);
      expect(app.requestsTo('GET', _path), hasLength(1));
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text(_title), findsNothing);
    });
  }

  testWidgets('the browser build never asks', (t) async {
    final app = updateApp((_) => jsonReply(200, updateRequiredJson), web: true);
    await app.pump(t);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', _path), isEmpty);
    expect(find.text(_title), findsNothing);
    // The browser's sign-in, which has no Google button yet.
    expect(
      find.textContaining('works in the HiCoach app on a phone'),
      findsOneWidget,
    );
  });

  testWidgets('a build with no version name never asks', (t) async {
    final app = updateApp(
      (_) => jsonReply(200, updateRequiredJson),
      version: null,
    );
    await app.pump(t);
    expect(app.requestsTo('GET', _path), isEmpty);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  for (final (name, android, web, says) in [
    ('an iPhone', false, false, startsWith('ios 2.0.0')),
    ('an Android phone', true, false, startsWith('android 2.0.0')),
    ('a browser', false, true, isNull),
  ]) {
    testWidgets('each request from $name says which app asks', (t) async {
      final app = updateApp(
        (_) => jsonReply(200, {'update_required': false}),
        token: 'tok',
        android: android,
        web: web,
      );
      await app.pump(t);
      final me = app.requestsTo('GET', '/api/v1/me').single;
      expect(me.headers['X-HiCoach-App'], says);
      expect(me.headers['Authorization'], 'Bearer tok');
    });
  }

  testWidgets("on a tablet it keeps a phone's width, as every screen does", (
    t,
  ) async {
    t.view
      ..physicalSize = const Size(1024, 768)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await updateApp((_) => jsonReply(200, updateRequiredJson)).pump(t);
    final button = find.byType(FilledButton);
    expect(t.getSize(button).width, lessThan(PhoneFrame.maxWidth));
    expect(t.getCenter(button).dx, 512);
  });

  testWidgets('back at the front it asks again, and a failed ask changes '
      'nothing', (t) async {
    ResponseBody Function(RequestOptions) answer = (_) =>
        jsonReply(200, {'update_required': false});
    final app = updateApp((o) => answer(o), token: 'tok');
    await app.pump(t);
    expect(find.text(_title), findsNothing);
    expect(find.text('Home'), findsWidgets);

    Future<void> front() async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
    }

    // HiCoach raised the oldest version while the app was in the background.
    answer = (_) => jsonReply(200, updateRequiredJson);
    await front();
    expect(app.requestsTo('GET', _path), hasLength(2));
    expect(find.text(_title), findsOneWidget);
    expect(find.text('Home'), findsNothing);

    // No signal the next time: the last answer stands.
    answer = offline;
    await front();
    expect(app.requestsTo('GET', _path), hasLength(3));
    expect(find.text(_title), findsOneWidget);

    // The server no longer asks for it: the app is back.
    answer = (_) => jsonReply(200, {'update_required': false});
    await front();
    expect(find.text(_title), findsNothing);
    expect(find.text('Home'), findsWidgets);
  });

  for (final phone in const [Size(390, 844), Size(320, 480)]) {
    testAt('Update required fits and scrolls', phone, 2, (t) async {
      await t.runAsync(loadAppFonts);
      final store = _Store(opens: false);
      await updateApp(
        (_) => jsonReply(200, updateRequiredJson),
        store: store,
      ).pump(t);
      // Nothing overflowed (an overflow fails the test), and every word is
      // whole: the title, the line and the button's label wrap.
      expect(t.takeException(), isNull);
      final button = find.widgetWithText(
        FilledButton,
        'Update on the App Store',
      );
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      expect(t.getSize(button).width, phone.width - 40);
      expect(t.getSize(button).height, greaterThanOrEqualTo(48));
      await t.tap(button);
      await t.pumpAndSettle();
      expect(store.opened, hasLength(1));
      // With the extra line the button is still reachable.
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.ensureVisible(find.text(_title));
      await t.pumpAndSettle();
      expect(find.text(_title).hitTestable(), findsOneWidget);
    });
  }
}
