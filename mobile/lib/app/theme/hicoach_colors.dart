import 'package:material_ui/material_ui.dart';

/// HiCoach colour tokens (docs/brand.md). Widgets read these through
/// `context.colors` and never use hex values directly.
@immutable
class HiCoachColors extends ThemeExtension<HiCoachColors> {
  const HiCoachColors({
    required this.emerald50,
    required this.emerald100,
    required this.emerald200,
    required this.emerald300,
    required this.emerald400,
    required this.emerald500,
    required this.emerald600,
    required this.emerald700,
    required this.emerald800,
    required this.emerald900,
    required this.emerald950,
    required this.ink,
    required this.ink2,
    required this.paper,
    required this.paper2,
    required this.line,
    required this.lineDark,
    required this.grey,
    required this.grey2,
    required this.greyOnDark,
    required this.gold,
    required this.goldSoft,
    required this.goldTint,
    required this.goldDeep,
    required this.silver,
    required this.silverDeep,
    required this.bronze,
    required this.bronzeDeep,
    required this.bronzeSoft,
    required this.iron,
    required this.ironDeep,
    required this.danger,
    required this.dangerSoft,
    required this.dangerDeep,
    required this.dangerOnDark,
    required this.amberSoft,
    required this.amber,
    required this.amberDeep,
  });

  /// The brand palette, exactly as in docs/brand.md.
  static const brand = HiCoachColors(
    emerald50: Color(0xFFEBFEF4),
    emerald100: Color(0xFFCFFCE3),
    emerald200: Color(0xFFA4F6CC),
    emerald300: Color(0xFF69ECB1),
    emerald400: Color(0xFF26D58C),
    emerald500: Color(0xFF09C07A),
    emerald600: Color(0xFF009C63),
    emerald700: Color(0xFF007D53),
    emerald800: Color(0xFF026343),
    emerald900: Color(0xFF035138),
    emerald950: Color(0xFF002E21),
    ink: Color(0xFF0B1311),
    ink2: Color(0xFF13201C),
    paper: Color(0xFFF6FAF8),
    paper2: Color(0xFFEEF3F0),
    line: Color(0xFFDDE6E1),
    lineDark: Color(0xFF1F2F2A),
    grey: Color(0xFF5D6B65),
    grey2: Color(0xFF8A978F),
    greyOnDark: Color(0xFFA9B6AF),
    gold: Color(0xFFC6A86A),
    goldSoft: Color(0xFFE7D9BB),
    goldTint: Color(0xFFFBF7EE),
    goldDeep: Color(0xFF9C7E42),
    silver: Color(0xFFC9CFD3),
    silverDeep: Color(0xFF808A90),
    bronze: Color(0xFFC88A55),
    bronzeDeep: Color(0xFF8E5A32),
    bronzeSoft: Color(0xFFE9C9A6),
    iron: Color(0xFF7A858B),
    ironDeep: Color(0xFF4E585D),
    danger: Color(0xFFB5443F),
    dangerSoft: Color(0xFFF6D5D1),
    dangerDeep: Color(0xFF7E2723),
    dangerOnDark: Color(0xFFF29A92),
    amberSoft: Color(0xFFFFF1CC),
    amber: Color(0xFFB86E00),
    amberDeep: Color(0xFF6E3E00),
  );

  final Color emerald50, emerald100, emerald200, emerald300, emerald400;

  /// Primary: logo, primary button fill (with [ink] text), verified seal.
  final Color emerald500;

  /// Pressed state of primary buttons.
  final Color emerald600;

  /// Emerald text and links on light backgrounds (never [emerald500]).
  final Color emerald700;
  final Color emerald800, emerald900, emerald950;
  final Color ink, ink2, paper, paper2, line, lineDark;

  /// Secondary text on light backgrounds.
  final Color grey;

  /// Placeholder and disabled text only.
  final Color grey2;

  /// Secondary text on [ink] and [ink2].
  final Color greyOnDark;

  /// Premium cues only; never text on light backgrounds.
  final Color gold;
  final Color goldSoft;

  /// Under a line HiCoach writes to people, with a Gold Soft edge.
  final Color goldTint;

  /// The leaderboard's crowns only (docs/brand.md, "Design rules", 9 Dec
  /// 2026): each metal's fill, and its deeper edge. Never text, never state.
  final Color goldDeep, silver, silverDeep, bronze, bronzeDeep, bronzeSoft;
  final Color iron, ironDeep;
  final Color danger;

  /// Money lost: the fill, its text, and the amount on [ink].
  final Color dangerSoft, dangerDeep, dangerOnDark;

  /// "This needs your answer", and nothing else: the fill ([amberSoft]), the
  /// border and icon ([amber]) and the text ([amberDeep]) of a chip or card
  /// the coach has to act on.
  final Color amberSoft, amber, amberDeep;

  @override
  HiCoachColors copyWith() => this;

  @override
  HiCoachColors lerp(ThemeExtension<HiCoachColors>? other, double t) => this;
}

extension HiCoachColorsContext on BuildContext {
  HiCoachColors get colors =>
      Theme.of(this).extension<HiCoachColors>() ?? HiCoachColors.brand;
}
