import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/auth/session_controller.dart';
import '../../core/format/sg_format.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/models/json_fields.dart';
import '../../core/widgets/segmented_control.dart';
import '../../core/widgets/told.dart';
import '../../core/widgets/whole_text.dart';

/// The answer of `GET /api/v1/coach/earnings_trend` (docs/api/README.md),
/// parsed strictly: a missing key or a wrong type is a [FormatException].
class EarningsTrend {
  const EarningsTrend({
    required this.period,
    required this.periods,
    required this.unit,
    required this.points,
    required this.totalLine,
    required this.averageCents,
    required this.averageLine,
  });

  /// `3m`, `12m`, a year such as `2026`, or `all`.
  final String period;
  final List<TrendPeriod> periods;

  /// `week` or `month`.
  final String unit;

  /// Oldest first.
  final List<TrendPoint> points;
  final String? totalLine;
  final int? averageCents;
  final String? averageLine;

  /// The calendar years the coach has earned in, the newest first.
  List<String> get years => [
    for (final p in periods)
      if (_isYear(p.key)) p.key,
  ];

  factory EarningsTrend.fromJson(Map<String, dynamic> json) {
    try {
      return EarningsTrend(
        period: json['period']! as String,
        periods: [
          for (final p in json['periods']! as List)
            TrendPeriod(
              (p as Map<String, dynamic>)['key']! as String,
              p['label']! as String,
            ),
        ],
        unit: json['unit']! as String,
        points: [
          for (final p in json['points']! as List)
            TrendPoint.fromJson(p as Map<String, dynamic>),
        ],
        totalLine: json['total_line'] as String?,
        averageCents: json['average_cents'] as int?,
        averageLine: json['average_line'] as String?,
      );
    } on TypeError catch (e) {
      throw FormatException('earnings_trend: $e');
    }
  }
}

bool _isYear(String key) => RegExp(r'^\d{4}$').hasMatch(key);

class TrendPeriod {
  const TrendPeriod(this.key, this.label);

  final String key;
  final String label;
}

class TrendPoint {
  const TrendPoint({
    required this.label,
    required this.longLabel,
    required this.cents,
    required this.soFar,
  });

  /// Under the graph: "Nov", "Jan 2027", "23 Nov".
  final String label;

  /// "November 2026", "Week of 23 Nov".
  final String longLabel;

  /// After HiCoach's fee; below zero when a chargeback outweighs the rest.
  final int cents;

  /// The week or month today is in, which isn't over.
  final bool soFar;

  factory TrendPoint.fromJson(Map<String, dynamic> json) => TrendPoint(
    label: json['label']! as String,
    longLabel: json['long_label']! as String,
    cents: json['cents']! as int,
    soFar: json['so_far']! as bool,
  );

  /// "November 2026 · S$612", "December 2026 so far · S$120".
  String get readout =>
      '$longLabel${soFar ? ' so far' : ''} · ${_money(cents)}';
}

/// "S$612", and "−S$80" for a week or month a chargeback took below zero.
String _money(int cents) =>
    cents < 0 ? '−${SgFormat.money(-cents)}' : SgFormat.money(cents);

/// The period picked on Home, kept while the app is open and the same login is
/// signed in; null until the coach picks one, so the server's default (12
/// months) is asked for.
final earningsTrendPeriodProvider =
    NotifierProvider<EarningsTrendPeriod, String?>(EarningsTrendPeriod.new);

class EarningsTrendPeriod extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(
      sessionControllerProvider.select((s) => s is SignedIn ? s.user.id : null),
    );
    return null;
  }

  void pick(String period) => state = period;
}

/// One period's trend; dropped when Home is left.
final earningsTrendProvider = FutureProvider.autoDispose
    .family<EarningsTrend, String?>(retry: (_, _) => null, (ref, period) async {
      final json = await ref
          .watch(apiClientProvider)
          .get('/api/v1/coach/earnings_trend', query: {'period': ?period});
      return readAnswer(() => EarningsTrend.fromJson(json));
    });

/// Home's earnings graph (docs/requirements.md, "An earnings trend graph on
/// Home"): the period buttons, the total and average in words, and a line
/// through each week's or month's earnings with the average dashed.
class EarningsTrendCard extends ConsumerStatefulWidget {
  const EarningsTrendCard({super.key});

  @override
  ConsumerState<EarningsTrendCard> createState() => _EarningsTrendCardState();
}

class _EarningsTrendCardState extends ConsumerState<EarningsTrendCard> {
  /// The last trend drawn, kept on screen while another period loads.
  EarningsTrend? _shown;

  void _pick(String period) =>
      ref.read(earningsTrendPeriodProvider.notifier).pick(period);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final period = ref.watch(earningsTrendPeriodProvider);
    final state = ref.watch(earningsTrendProvider(period));
    final trend = state.value ?? _shown;
    if (state.value != null) _shown = state.value;
    final loading = state.isLoading && state.value == null;

    final Widget body;
    if (trend == null && state.hasError) {
      final failed = HcTold(
        child: Text(
          "Couldn't load your earnings.",
          style: HiCoachText.label.copyWith(color: c.grey),
        ),
      );
      final reload = TextButton(
        onPressed: () => ref.invalidate(earningsTrendProvider(period)),
        // Not "Try again": Home's own failure says that, and a sheet
        // over Home may say it too.
        child: const Text('Reload'),
      );
      // With large text, Reload goes under the words, which keep the width.
      body = HcLayout.largeTextOf(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [failed, reload],
            )
          : Row(
              children: [
                Expanded(child: failed),
                reload,
              ],
            );
    } else if (trend == null) {
      body = SizedBox(
        height: 200,
        child: Center(
          child: CircularProgressIndicator(
            color: c.emerald700,
            semanticsLabel: 'Loading',
          ),
        ),
      );
    } else {
      body = _TrendBody(
        key: ValueKey('trend-${trend.period}'),
        trend: trend,
        loading: loading,
        onPick: _pick,
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: body,
    );
  }
}

class _TrendBody extends StatelessWidget {
  const _TrendBody({
    super.key,
    required this.trend,
    required this.loading,
    required this.onPick,
  });

  final EarningsTrend trend;

  /// Another period is on its way; this one stays, dimmed.
  final bool loading;
  final ValueChanged<String> onPick;

  static const _segments = ['3m', '12m', 'year', 'all'];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = trend;
    final years = t.years;
    final isYear = _isYear(t.period);
    final selected = _segments.indexOf(isYear ? 'year' : t.period);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          t.unit == 'week' ? 'Week by week' : 'Month by month',
          style: HiCoachText.labelStrong.copyWith(color: c.grey),
        ),
        const SizedBox(height: HiCoachShape.space8),
        HcSegmentedControl(
          segments: [
            const HcSegment('3 months'),
            const HcSegment('12 months'),
            HcSegment('Year', enabled: years.isNotEmpty),
            const HcSegment('All time'),
          ],
          selectedIndex: selected < 0 ? 1 : selected,
          onChanged: (i) {
            final key = _segments[i];
            if (key != 'year') {
              onPick(key);
            } else if (!isYear) {
              onPick(years.first);
            }
          },
        ),
        if (isYear) ...[
          const SizedBox(height: HiCoachShape.space8),
          _YearStepper(year: t.period, years: years, onPick: onPick),
        ],
        const SizedBox(height: HiCoachShape.space16),
        AnimatedOpacity(
          opacity: loading ? 0.5 : 1,
          duration: const Duration(milliseconds: 150),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (t.totalLine != null)
                HcWholeWords(
                  t.totalLine!,
                  semanticsLabel: SgFormat.spoken(t.totalLine!),
                  style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                ),
              EarningsTrendGraph(trend: t),
            ],
          ),
        ),
      ],
    );
  }
}

/// The average, the amount of the point touched or hovered (the latest until
/// then) and the line. Also on "Earnings" (features/insights).
class EarningsTrendGraph extends StatefulWidget {
  const EarningsTrendGraph({super.key, required this.trend});

  final EarningsTrend trend;

  @override
  State<EarningsTrendGraph> createState() => _EarningsTrendGraphState();
}

class _EarningsTrendGraphState extends State<EarningsTrendGraph> {
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = widget.trend;
    final points = t.points;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (t.averageLine != null) ...[
          const SizedBox(height: 2),
          Row(
            children: [
              ExcludeSemantics(
                child: CustomPaint(
                  size: const Size(16, 2),
                  painter: _DashPainter(c.grey),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  t.averageLine!,
                  semanticsLabel: SgFormat.spoken(t.averageLine!),
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
              ),
            ],
          ),
        ],
        if (points.isNotEmpty) ...[
          const SizedBox(height: HiCoachShape.space12),
          Text(
            points[_picked ?? points.length - 1].readout,
            key: const ValueKey('trend-readout'),
            semanticsLabel: SgFormat.spoken(
              points[_picked ?? points.length - 1].readout,
            ),
            style: HiCoachText.label.copyWith(
              color: c.emerald800,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: HiCoachShape.space8),
          _TrendChart(
            points: points,
            averageCents: t.averageCents,
            picked: _picked,
            onPick: (i) => setState(() => _picked = i),
          ),
        ],
      ],
    );
  }
}

/// "‹ 2026 ›": steps between the years the coach has earned in.
class _YearStepper extends StatelessWidget {
  const _YearStepper({
    required this.year,
    required this.years,
    required this.onPick,
  });

  final String year;

  /// The newest first.
  final List<String> years;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final i = years.indexOf(year);
    final older = i >= 0 && i < years.length - 1 ? years[i + 1] : null;
    final newer = i > 0 ? years[i - 1] : null;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: older == null ? null : 'Show $older',
          onPressed: older == null ? null : () => onPick(older),
          icon: const Icon(Symbols.chevron_left_rounded),
          color: c.ink,
          disabledColor: c.grey2,
        ),
        SizedBox(
          width: 64,
          child: Text(
            year,
            textAlign: TextAlign.center,
            style: HiCoachText.price.copyWith(color: c.ink),
          ),
        ),
        IconButton(
          tooltip: newer == null ? null : 'Show $newer',
          onPressed: newer == null ? null : () => onPick(newer),
          icon: const Icon(Symbols.chevron_right_rounded),
          color: c.ink,
          disabledColor: c.grey2,
        ),
      ],
    );
  }
}

/// The line, drawn in once, with a hit area for each point: touching,
/// dragging across or hovering picks the nearest one, and a screen reader
/// reads each point as its own item.
class _TrendChart extends StatelessWidget {
  const _TrendChart({
    required this.points,
    required this.averageCents,
    required this.picked,
    required this.onPick,
  });

  final List<TrendPoint> points;
  final int? averageCents;
  final int? picked;
  final ValueChanged<int> onPick;

  static const height = 180.0;

  int _nearest(double dx, double width) {
    final layout = _ChartLayout(width, points.length);
    var best = 0;
    for (var i = 1; i < points.length; i++) {
      if ((layout.x(i) - dx).abs() < (layout.x(best) - dx).abs()) best = i;
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final still = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        void pickAt(Offset p) => onPick(_nearest(p.dx, width));
        return SizedBox(
          height: height,
          child: Stack(
            children: [
              Positioned.fill(
                child: ExcludeSemantics(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: still
                        ? Duration.zero
                        : const Duration(milliseconds: 700),
                    curve: Curves.easeOutCubic,
                    builder: (context, reveal, _) => CustomPaint(
                      key: const ValueKey('trend-chart'),
                      painter: _TrendPainter(
                        points: points,
                        averageCents: averageCents,
                        picked: picked,
                        reveal: reveal,
                        colors: c,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: MouseRegion(
                  onHover: (e) => pickAt(e.localPosition),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    // Each month below is its own labelled button for screen
                    // readers; the finger's tap-and-drag adds nothing to them.
                    excludeFromSemantics: true,
                    onTapDown: (d) => pickAt(d.localPosition),
                    onHorizontalDragStart: (d) => pickAt(d.localPosition),
                    onHorizontalDragUpdate: (d) => pickAt(d.localPosition),
                    child: Row(
                      children: [
                        for (var i = 0; i < points.length; i++)
                          Expanded(
                            child: Semantics(
                              container: true,
                              button: true,
                              selected: picked == i,
                              label: SgFormat.spoken(points[i].readout),
                              onTap: () => onPick(i),
                              child: const SizedBox.expand(),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Where things sit in the chart: the plot between a column of amounts on
/// the left and the labels underneath.
class _ChartLayout {
  _ChartLayout(this.width, this.count);

  final double width;
  final int count;

  static const left = 52.0;
  static const right = 8.0;
  static const top = 8.0;
  static const bottom = 24.0;

  double x(int i) {
    final plot = width - left - right;
    return count == 1 ? left + plot / 2 : left + plot * i / (count - 1);
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter({
    required this.points,
    required this.averageCents,
    required this.picked,
    required this.reveal,
    required this.colors,
  });

  final List<TrendPoint> points;
  final int? averageCents;
  final int? picked;

  /// 0 to 1: how much of the line has drawn in.
  final double reveal;
  final HiCoachColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors;
    final layout = _ChartLayout(size.width, points.length);
    final plotBottom = size.height - _ChartLayout.bottom;
    final plotHeight = plotBottom - _ChartLayout.top;
    final values = [for (final p in points) p.cents, ?averageCents];
    final top = _niceTop(values.reduce(math.max));
    final low = math.min(0, values.reduce(math.min));
    double y(int cents) =>
        plotBottom - plotHeight * (cents - low) / math.max(1, top - low);

    // The scale: the top amount and the zero line, light, with their figures.
    final grid = Paint()
      ..color = c.line
      ..strokeWidth = 1;
    for (final v in {top, 0}) {
      canvas.drawLine(
        Offset(_ChartLayout.left, y(v)),
        Offset(size.width - _ChartLayout.right, y(v)),
        grid,
      );
      _text(
        canvas,
        _compact(v),
        Offset(0, y(v) - 8),
        HiCoachText.caption.copyWith(color: c.grey),
        width: _ChartLayout.left - 6,
        align: TextAlign.right,
      );
    }

    // The labels under the graph: about five, spread evenly, always the
    // first and the last, none crowding the last. A wide last one ("Jan
    // 2027") ends where the graph does, clear of the card's edge.
    final lastIndex = points.length - 1;
    final step = math.max(1, (lastIndex / 4).ceil());
    var nextStart = double.infinity;
    for (var i = lastIndex; i >= 0; i--) {
      final labelled =
          i == 0 ||
          i == lastIndex ||
          (i % step == 0 && lastIndex - i >= step / 2);
      if (!labelled) continue;
      final label = _label(
        points[i].label,
        HiCoachText.caption.copyWith(
          color: picked == i ? c.ink : c.grey,
          fontWeight: picked == i ? FontWeight.w600 : null,
        ),
      );
      final start = math.min(
        layout.x(i) - label.width / 2,
        size.width - label.width,
      );
      if (start + label.width + 4 <= nextStart) {
        label.paint(canvas, Offset(start, plotBottom + 6));
        nextStart = start;
      }
      label.dispose();
    }

    // Everything right of the reveal is hidden while the line draws in.
    canvas.save();
    canvas.clipRect(
      Rect.fromLTRB(
        0,
        0,
        _ChartLayout.left + (size.width - _ChartLayout.left) * reveal,
        size.height,
      ),
    );

    final line = Path();
    final area = Path();
    for (var i = 0; i < points.length; i++) {
      final p = Offset(layout.x(i), y(points[i].cents));
      if (i == 0) {
        line.moveTo(p.dx, p.dy);
        area.moveTo(p.dx, y(0));
        area.lineTo(p.dx, p.dy);
      } else {
        line.lineTo(p.dx, p.dy);
        area.lineTo(p.dx, p.dy);
      }
    }
    if (points.length > 1) {
      area
        ..lineTo(layout.x(points.length - 1), y(0))
        ..close();
      // A flat tint, not a gradient (docs/brand.md: gradients are out).
      canvas.drawPath(area, Paint()..color = c.emerald50);
    }

    // The week or month that isn't over joins the line dashed.
    final solid = Paint()
      ..color = c.emerald600
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final openEnd = points.length > 1 && points.last.soFar;
    if (openEnd) {
      final n = points.length;
      final whole = Path();
      for (var i = 0; i < n - 1; i++) {
        final p = Offset(layout.x(i), y(points[i].cents));
        if (i == 0) {
          whole.moveTo(p.dx, p.dy);
        } else {
          whole.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(whole, solid);
      _dashed(
        canvas,
        Offset(layout.x(n - 2), y(points[n - 2].cents)),
        Offset(layout.x(n - 1), y(points[n - 1].cents)),
        solid,
        dash: 5,
        gap: 4,
      );
    } else if (points.length > 1) {
      canvas.drawPath(line, solid);
    }

    if (averageCents != null) {
      _dashed(
        canvas,
        Offset(_ChartLayout.left, y(averageCents!)),
        Offset(size.width - _ChartLayout.right, y(averageCents!)),
        Paint()
          ..color = c.grey
          ..strokeWidth = 1.5,
        dash: 4,
        gap: 4,
      );
    }

    if (picked != null) {
      final x = layout.x(picked!);
      canvas.drawLine(
        Offset(x, _ChartLayout.top),
        Offset(x, plotBottom),
        Paint()
          ..color = c.grey2
          ..strokeWidth = 1,
      );
    }

    for (var i = 0; i < points.length; i++) {
      final p = Offset(layout.x(i), y(points[i].cents));
      final big = picked == i;
      final r = big ? 6.0 : 4.0;
      if (points[i].soFar) {
        canvas.drawCircle(p, r, Paint()..color = c.paper);
        canvas.drawCircle(
          p,
          r,
          Paint()
            ..color = c.emerald600
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      } else {
        canvas.drawCircle(p, r + 1.5, Paint()..color = c.paper);
        canvas.drawCircle(p, r, Paint()..color = c.emerald600);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TrendPainter old) =>
      old.points != points ||
      old.averageCents != averageCents ||
      old.picked != picked ||
      old.reveal != reveal ||
      old.colors != colors;
}

/// A round amount at or above [cents] for the top of the scale: 1, 2, 2.5 or
/// 5 times a power of ten, in dollars.
int _niceTop(int cents) {
  if (cents <= 0) return 10000;
  final dollars = cents / 100;
  final power = math
      .pow(10, (math.log(dollars) / math.ln10).floor())
      .toDouble();
  for (final m in [1.0, 2.0, 2.5, 5.0, 10.0]) {
    if (m * power >= dollars) return (m * power * 100).round();
  }
  return (10 * power * 100).round();
}

/// "S$0", "S$600", "S$1.2k", "S$25k".
String _compact(int cents) {
  final dollars = cents / 100;
  if (dollars.abs() < 1000) return _money((dollars.round()) * 100);
  final k = dollars / 1000;
  final text = k == k.roundToDouble() || k.abs() >= 10
      ? k.round().toString()
      : k.toStringAsFixed(1);
  return '${dollars < 0 ? '−' : ''}S\$${text.replaceFirst('-', '')}k';
}

TextPainter _label(String text, TextStyle style) => TextPainter(
  text: TextSpan(text: text, style: style),
  textDirection: TextDirection.ltr,
  maxLines: 1,
  ellipsis: '…',
)..layout(maxWidth: 64);

void _text(
  Canvas canvas,
  String text,
  Offset at,
  TextStyle style, {
  required double width,
  required TextAlign align,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textAlign: align,
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  )..layout(minWidth: width, maxWidth: width);
  painter.paint(canvas, at);
  painter.dispose();
}

void _dashed(
  Canvas canvas,
  Offset from,
  Offset to,
  Paint paint, {
  required double dash,
  required double gap,
}) {
  final length = (to - from).distance;
  if (length == 0) return;
  final dir = (to - from) / length;
  for (var d = 0.0; d < length; d += dash + gap) {
    final end = math.min(d + dash, length);
    canvas.drawLine(from + dir * d, from + dir * end, paint);
  }
}

/// The short dashed swatch beside "S$402 a month on average".
class _DashPainter extends CustomPainter {
  _DashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => _dashed(
    canvas,
    Offset(0, size.height / 2),
    Offset(size.width, size.height / 2),
    Paint()
      ..color = color
      ..strokeWidth = 1.5,
    dash: 4,
    gap: 4,
  );

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}
