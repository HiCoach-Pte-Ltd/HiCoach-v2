import 'package:material_ui/material_ui.dart';

/// The layout for computers (docs/requirements.md, "Coach in the browser"):
/// a window at least this wide gets the side menu and wide screens.
const wideLayoutMinWidth = 1024.0;

/// The widest a screen that is not a tab is laid out beside the menu, about
/// a phone's width: forms read best at this width.
const wideReadingWidth = 560.0;

/// Tells screens whether they are in the layout for computers, where the
/// side menu replaces the bottom tabs.
class HcLayout extends InheritedWidget {
  const HcLayout({super.key, required this.wide, required super.child});

  final bool wide;

  static bool wideOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HcLayout>()?.wide ?? false;

  /// How large the phone's text is set: 1 as usual, 2 at 200%. Widths and
  /// heights that grow with the text are multiplied by this, never given to
  /// `TextScaler.scale`: Android 14 and later grow small letters by the whole
  /// setting and large ones hardly at all, so there `scale(100)` is 100 at
  /// 200% too.
  static double textSizeOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1);

  /// Text set larger than 130% in the phone's settings: rows that sit side by
  /// side at normal size stack instead, so nothing is cut or squeezed.
  static bool largeTextOf(BuildContext context) =>
      // Android's own 130% can come out a hair over.
      textSizeOf(context) > 1.301;

  /// [largeTextOf], or text at 130% on a phone narrower than most, which
  /// leaves a name beside a time or a button as little room.
  static bool crowdedOf(BuildContext context) =>
      largeTextOf(context) ||
      MediaQuery.sizeOf(context).width < 295 * textSizeOf(context);

  /// Too little height to keep a page's top in place over its list: large
  /// text, a phone on its side, or text at 130% on the shortest phones.
  static bool lowOf(BuildContext context) =>
      largeTextOf(context) ||
      MediaQuery.sizeOf(context).height < 480 * textSizeOf(context);

  @override
  bool updateShouldNotify(HcLayout old) => old.wide != wide;
}
