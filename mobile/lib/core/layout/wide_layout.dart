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

  @override
  bool updateShouldNotify(HcLayout old) => old.wide != wide;
}
