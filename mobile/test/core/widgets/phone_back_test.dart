import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/widgets/phone_back.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/sides_test.dart' show sidesApp;

/// Seen on Android, 23 Dec 2026: Back on New lesson left the app, and the
/// form went with it, while the arrow on the page goes to Home.
void main() {
  Future<bool> back(WidgetTester t) async {
    final handled = await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    return handled;
  }

  testWidgets("Android's Back on New lesson and Invite goes to Home, and "
      'there leaves the app', (t) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = sidesApp(['coach']);
    await app.pump(t);
    final router = app.container.read(routerProvider);
    for (final button in ['New lesson', 'Invite']) {
      await t.tap(find.text(button).first);
      await t.pumpAndSettle();
      expect(router.state.uri.path, isNot(Routes.home), reason: button);
      expect(await back(t), isTrue);
      expect(router.state.uri.path, Routes.home, reason: button);
    }
    expect(await back(t), isFalse);
  });

  /// A long page at /page, which goes to / when nothing lies under it.
  GoRouter pages(String start, {required bool busy}) => GoRouter(
    initialLocation: start,
    routes: [
      GoRoute(path: '/', builder: (_, _) => const Text('Parent')),
      GoRoute(
        path: '/page',
        builder: (context, _) => Material(
          child: ListView(
            children: [
              HcPhoneBack(
                onBack: busy ? null : () => context.go('/'),
                builder: (_) => const Text('Page'),
              ),
              for (var i = 0; i < 40; i++) const SizedBox(height: 200),
            ],
          ),
        ),
      ),
    ],
  );

  testWidgets('it still works once the top of a long page has gone', (t) async {
    await t.pumpWidget(
      MaterialApp.router(routerConfig: pages('/page', busy: false)),
    );
    await t.drag(find.byType(ListView), const Offset(0, -3000));
    await t.pumpAndSettle();
    expect(await back(t), isTrue);
    expect(find.text('Parent'), findsOneWidget);
  });

  testWidgets('while something is being sent it stays', (t) async {
    await t.pumpWidget(
      MaterialApp.router(routerConfig: pages('/page', busy: true)),
    );
    expect(await back(t), isTrue);
    expect(find.text('Page'), findsOneWidget);
  });

  testWidgets('with a page under it, Back is the usual one', (t) async {
    final router = pages('/', busy: true);
    await t.pumpWidget(MaterialApp.router(routerConfig: router));
    router.push('/page');
    await t.pumpAndSettle();
    expect(await back(t), isTrue);
    expect(find.text('Parent'), findsOneWidget);
  });
}
