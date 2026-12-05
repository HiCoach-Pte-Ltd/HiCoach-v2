import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/app.dart';
import 'package:hi_coach/app/router.dart';

void main() {
  testWidgets('starts on the welcome screen', (t) async {
    await t.pumpWidget(HiCoachApp(router: buildRouter()));
    expect(find.text('Coach more.'), findsOneWidget);
  });

  testWidgets('/home and /schedule are placeholder routes', (t) async {
    final router = buildRouter(initialLocation: '/home');
    await t.pumpWidget(HiCoachApp(router: router));
    expect(find.text('Home'), findsOneWidget);
    router.go('/schedule');
    await t.pumpAndSettle();
    expect(find.text('Schedule'), findsOneWidget);
    expect(find.text('Home'), findsNothing);
  });
}
