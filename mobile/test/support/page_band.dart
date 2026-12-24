import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/hicoach_logo.dart';
import 'package:hi_coach/core/widgets/page_band.dart';

/// The page has the one kind of top (docs/brand.md) with [title] in it.
void expectPageBand(String title) => expect(
  find.descendant(of: find.byType(HcPageBand), matching: find.text(title)),
  findsOneWidget,
);

/// The page of signing up has HiCoach's logo, light on the dark top, where
/// Back would stand.
void expectSignUpLogo(WidgetTester t) {
  final logo = find.descendant(
    of: find.byType(HcPageBand),
    matching: find.byType(HiCoachLockup),
  );
  expect(t.widget<HiCoachLockup>(logo).reversed, isTrue);
  expect(find.byTooltip('Back'), findsNothing);
}
