import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/app.dart';
import 'package:hi_coach/core/widgets/hicoach_logo.dart';

void main() {
  testWidgets('welcome screen shows the brand lockup and tagline', (
    tester,
  ) async {
    await tester.pumpWidget(const HiCoachApp());

    expect(find.byType(HiCoachMark), findsOneWidget);
    expect(find.text('HiCoach'), findsOneWidget);
    expect(find.text('Coach more.'), findsOneWidget);
    expect(find.text('Chase less.'), findsOneWidget);
    expect(
      find.text('Run your coaching like a real business.'),
      findsOneWidget,
    );
  });
}
