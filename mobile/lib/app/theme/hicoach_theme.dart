import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'hicoach_colors.dart';
import 'hicoach_text.dart';

/// shortcut: the icon package also ships its Outlined and Sharp fonts, which
/// the app doesn't use, and a build keeps a font that no icon uses whole
/// (about 19 MB, all downloaded when the web app starts). One icon from each
/// lets the build cut them down to a few KB. Drop this if the package ever
/// ships its styles separately.
const unusedSymbolStylesKeptSmall = [Symbols.circle, Symbols.circle_sharp];

/// Shape and spacing tokens (docs/brand.md).
abstract final class HiCoachShape {
  static const double radiusSm = 10;
  static const double radiusMd = 13;
  static const double radiusLg = 20;
  static const double radiusPill = 100;

  /// Minimum size of anything tappable.
  static const double tapTarget = 48;

  /// Screen margin (space-20).
  static const double margin = 20;

  /// Spacing scale (tokens.json: space-4 ... space-40).
  static const double space4 = 4;
  static const double space8 = 8;
  static const double space12 = 12;
  static const double space16 = 16;
  static const double space20 = 20;
  static const double space24 = 24;
  static const double space32 = 32;
  static const double space40 = 40;

  /// Raised cards only (tokens.json: shadowCard).
  static const BoxShadow shadowCard = BoxShadow(
    color: Color(0x40000000),
    offset: Offset(0, 14),
    blurRadius: 30,
    spreadRadius: -20,
  );
}

/// A button's edge: the 2px Emerald 700 ring while Tab is on it
/// (docs/brand.md, "States"; Emerald 400 on Ink), else [rest]. A button with an
/// edge of its own sets it with this, through `copyWith`: the `side` of
/// `styleFrom` would take the ring away.
WidgetStateProperty<BorderSide?> hcButtonSide(
  HiCoachColors c, {
  BorderSide? rest,
  bool onDark = false,
}) => WidgetStateProperty.resolveWith(
  (states) => states.contains(WidgetState.focused)
      ? BorderSide(color: onDark ? c.emerald400 : c.emerald700, width: 2)
      : rest,
);

/// A button's words stay in its middle when large text puts them on two lines.
Widget _centredWords(BuildContext _, Set<WidgetState> _, Widget? words) =>
    DefaultTextStyle.merge(
      textAlign: TextAlign.center,
      child: words ?? const SizedBox.shrink(),
    );

/// The look of a button that can't be undone (Cancel, Delete, Decline): Danger
/// words and edge on Paper, Grey while it is off, and the focus ring in
/// Emerald 700 (docs/brand.md, "Core components").
ButtonStyle dangerButtonStyle(HiCoachColors c, {bool ready = true}) =>
    OutlinedButton.styleFrom(
      backgroundColor: c.paper,
      foregroundColor: c.danger,
      disabledForegroundColor: c.grey,
      disabledBackgroundColor: c.paper2,
    ).copyWith(
      side: hcButtonSide(
        c,
        rest: BorderSide(color: ready ? c.danger : c.line, width: 1.5),
      ),
    );

/// The app's light theme, built only from brand tokens.
/// Primary buttons: Ink text on Emerald 500 (decided 2 Dec 2026).
ThemeData buildHiCoachTheme() {
  const c = HiCoachColors.brand;
  final radiusMd = BorderRadius.circular(HiCoachShape.radiusMd);

  final scheme =
      ColorScheme.fromSeed(
        seedColor: c.emerald500,
        brightness: Brightness.light,
      ).copyWith(
        primary: c.emerald500,
        onPrimary: c.ink,
        secondary: c.ink,
        onSecondary: c.paper,
        surface: c.paper,
        onSurface: c.ink,
        onSurfaceVariant: c.grey,
        outline: c.line,
        outlineVariant: c.line,
        error: c.danger,
        onError: Colors.white,
      );

  final textTheme = TextTheme(
    displayLarge: HiCoachText.displayLarge,
    headlineMedium: HiCoachText.title1,
    titleLarge: HiCoachText.title2,
    titleMedium: HiCoachText.bodyStrong,
    bodyLarge: HiCoachText.bodyText,
    bodyMedium: HiCoachText.bodyText,
    labelLarge: HiCoachText.bodyStrong,
    labelMedium: HiCoachText.label,
    bodySmall: HiCoachText.caption,
  ).apply(bodyColor: c.ink, displayColor: c.ink);

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    // What a dropdown says while it is off; Flutter's own is 2.7:1.
    disabledColor: c.grey,
    scaffoldBackgroundColor: c.paper,
    fontFamily: HiCoachText.body,
    textTheme: textTheme,
    extensions: const [HiCoachColors.brand],
    // Material Symbols Rounded, outlined (docs/brand.md, icons): weight 360
    // reads like the brand's 1.8px line. The colour is Flutter's own default.
    iconTheme: IconThemeData(
      color: kDefaultIconDarkColor,
      fill: 0,
      weight: 360,
      grade: 0,
      opticalSize: 24,
    ),
    // Emerald 700 on Paper is 5:1; Emerald 500 is 2.3:1, under the 3:1 a
    // loading circle needs.
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.emerald700),
    appBarTheme: AppBarTheme(
      backgroundColor: c.paper,
      foregroundColor: c.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: HiCoachText.title2.copyWith(color: c.ink),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(
          Size(64, HiCoachShape.tapTarget),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: radiusMd),
        ),
        textStyle: const WidgetStatePropertyAll(HiCoachText.bodyStrong),
        foregroundBuilder: _centredWords,
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return c.paper2;
          if (states.contains(WidgetState.pressed)) return c.emerald600;
          return c.emerald500;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return c.grey;
          return c.ink;
        }),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        // The overlay is off, so keyboard focus needs a ring of its own. Off,
        // it has a Line edge: its Paper 2 is also the page's colour.
        side: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? BorderSide(color: c.line)
              : hcButtonSide(c).resolve(states),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(
          Size(64, HiCoachShape.tapTarget),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: radiusMd),
        ),
        textStyle: const WidgetStatePropertyAll(HiCoachText.bodyStrong),
        foregroundBuilder: _centredWords,
        backgroundColor: WidgetStatePropertyAll(c.paper2),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return c.grey;
          return c.ink;
        }),
        side: hcButtonSide(c, rest: BorderSide(color: c.line)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.emerald700,
        disabledForegroundColor: c.grey,
        minimumSize: const Size(48, HiCoachShape.tapTarget),
        textStyle: HiCoachText.bodyStrong,
        // Seen under the pointer, while pressed and on focus: the other buttons'
        // corners, not Flutter's pill.
        shape: RoundedRectangleBorder(borderRadius: radiusMd),
      ).copyWith(side: hcButtonSide(c)),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(side: hcButtonSide(c)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.paper,
      // A box's edge and its example text are Grey, not Line and Grey 2: a
      // control's edge needs 3:1 (docs/brand.md, "Boxes to type or pick in
      // have a Grey edge"; coach screens audit, finding 5).
      hintStyle: HiCoachText.bodyText.copyWith(color: c.grey),
      labelStyle: HiCoachText.label.copyWith(color: c.grey),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: radiusMd,
        borderSide: BorderSide(color: c.grey),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radiusMd,
        borderSide: BorderSide(color: c.grey),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: radiusMd,
        borderSide: BorderSide(color: c.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radiusMd,
        borderSide: BorderSide(color: c.emerald700, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: radiusMd,
        borderSide: BorderSide(color: c.danger),
      ),
    ),
    // As hicoach.app's switch (web.css, ".web-toggle"): off is a Paper 2
    // track with a Grey edge and a Grey thumb, which a coach can see (coach
    // screens audit, finding 4: the default was 1.2:1); on is Emerald 700
    // with a Paper thumb at the right. The thumb's place says it too.
    switchTheme: SwitchThemeData(
      // Switched off while it works, it is Grey and still says on or off.
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (!states.contains(WidgetState.selected)) return c.paper2;
        return states.contains(WidgetState.disabled) ? c.grey : c.emerald700;
      }),
      trackOutlineColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return c.grey;
        return states.contains(WidgetState.selected) ? c.emerald700 : c.grey;
      }),
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? c.paper : c.grey,
      ),
    ),
    cardTheme: CardThemeData(
      color: c.paper,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
        side: BorderSide(color: c.line),
      ),
    ),
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    // A question or a calendar over the screen is a card: Paper, with a card's
    // title (docs/brand.md, "Cards and sheets" and title2).
    dialogTheme: DialogThemeData(
      backgroundColor: c.paper,
      titleTextStyle: HiCoachText.title2.copyWith(color: c.ink),
      contentTextStyle: HiCoachText.bodyText.copyWith(color: c.ink),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: c.paper,
      headerHeadlineStyle: HiCoachText.title1,
      headerForegroundColor: c.ink,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      // Today when another day is picked: Emerald 500 on Paper is 2.3:1.
      todayForegroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return c.grey;
        return states.contains(WidgetState.selected) ? c.ink : c.emerald700;
      }),
      todayBorder: BorderSide(color: c.emerald700),
    ),
  );
}
