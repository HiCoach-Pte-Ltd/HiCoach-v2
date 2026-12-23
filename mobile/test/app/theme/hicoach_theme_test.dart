import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/app/theme/hicoach_text.dart';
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

  // docs/brand.md: buttons have radiusMd. A text button's shape shows under the
  // pointer, while pressed and on focus.
  test('every kind of button has the same corners', () {
    final theme = buildHiCoachTheme();
    final shapes = [
      theme.filledButtonTheme.style,
      theme.outlinedButtonTheme.style,
      theme.textButtonTheme.style,
    ].map((style) => style!.shape!.resolve({}));
    expect(
      shapes,
      everyElement(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
        ),
      ),
    );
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

  // A control's edge needs 3:1 against what is around it (WCAG 1.4.11).
  test('text boxes have an edge and example text a coach can see', () {
    final input = buildHiCoachTheme().inputDecorationTheme;
    final edge = (input.enabledBorder! as OutlineInputBorder).borderSide.color;
    expect(input.fillColor, c.paper);
    expect(contrast(edge, c.paper), greaterThanOrEqualTo(3));
    expect(
      contrast(input.hintStyle!.color!, c.paper),
      greaterThanOrEqualTo(4.5),
    );
  });

  test('questions and calendars are Paper cards with a card title', () {
    final theme = buildHiCoachTheme();
    expect(theme.dialogTheme.backgroundColor, c.paper);
    expect(theme.dialogTheme.titleTextStyle!.fontFamily, HiCoachText.display);
    expect(theme.datePickerTheme.backgroundColor, c.paper);
    // Today's number when another day is picked.
    expect(
      contrast(
        theme.datePickerTheme.todayForegroundColor!.resolve({})!,
        c.paper,
      ),
      greaterThanOrEqualTo(4.5),
    );
  });

  test('a switch shows off and on plainly, off included', () {
    final s = buildHiCoachTheme().switchTheme;
    const off = <WidgetState>{};
    const on = {WidgetState.selected};
    expect(
      contrast(s.trackOutlineColor!.resolve(off)!, c.paper),
      greaterThanOrEqualTo(3),
    );
    expect(
      contrast(s.thumbColor!.resolve(off)!, s.trackColor!.resolve(off)!),
      greaterThanOrEqualTo(3),
    );
    expect(
      contrast(s.trackColor!.resolve(on)!, c.paper),
      greaterThanOrEqualTo(3),
    );
    expect(
      contrast(s.thumbColor!.resolve(on)!, s.trackColor!.resolve(on)!),
      greaterThanOrEqualTo(3),
    );
    // Switched off while it saves, it still has its edge and its side.
    for (final state in [off, on]) {
      final busy = {...state, WidgetState.disabled};
      final track = s.trackColor!.resolve(busy)!;
      expect(
        contrast(s.trackOutlineColor!.resolve(busy)!, c.paper),
        greaterThanOrEqualTo(3),
      );
      expect(
        contrast(s.thumbColor!.resolve(busy)!, track),
        greaterThanOrEqualTo(3),
      );
    }
  });

  test('white on Emerald 500 stays out: it fails contrast', () {
    expect(contrast(Colors.white, c.emerald500), lessThan(4.5));
  });
}
