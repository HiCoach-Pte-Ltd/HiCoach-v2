import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';

/// WCAG contrast ratio between two opaque colours.
double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  const c = HiCoachColors.brand;

  test('palette matches docs/brand.md', () {
    expect(c.emerald500, const Color(0xFF09C07A));
    expect(c.emerald700, const Color(0xFF007D53));
    expect(c.ink, const Color(0xFF0B1311));
    expect(c.paper, const Color(0xFFF6FAF8));
    expect(c.gold, const Color(0xFFC6A86A));
  });

  test('primary buttons are Ink on Emerald 500, pressed Emerald 600', () {
    final style = buildHiCoachTheme().filledButtonTheme.style!;
    expect(style.backgroundColor!.resolve({}), c.emerald500);
    expect(style.backgroundColor!.resolve({WidgetState.pressed}), c.emerald600);
    expect(style.foregroundColor!.resolve({}), c.ink);
    expect(style.minimumSize!.resolve({})!.height, greaterThanOrEqualTo(44));
  });

  test('text pairings used in the app pass WCAG AA (4.5:1)', () {
    final pairs = <String, double>{
      'ink on emerald500 (primary button)': contrast(c.ink, c.emerald500),
      'ink on emerald600 (pressed)': contrast(c.ink, c.emerald600),
      'ink on paper': contrast(c.ink, c.paper),
      'grey on paper': contrast(c.grey, c.paper),
      'emerald700 on paper (links)': contrast(c.emerald700, c.paper),
      'emerald400 on ink': contrast(c.emerald400, c.ink),
      'greyOnDark on ink': contrast(c.greyOnDark, c.ink),
      'emerald800 on emerald50': contrast(c.emerald800, c.emerald50),
    };
    pairs.forEach((name, ratio) {
      expect(
        ratio,
        greaterThanOrEqualTo(4.5),
        reason: '$name is ${ratio.toStringAsFixed(2)}:1',
      );
    });
  });

  test('white on Emerald 500 stays out: it fails contrast', () {
    expect(contrast(Colors.white, c.emerald500), lessThan(4.5));
  });
}
