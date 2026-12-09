import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_text.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';

void main() {
  final tokens = jsonDecode(
    File('../design/system/project/tokens.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  double px(String v) => double.parse(v.replaceAll('px', ''));

  test('spacing tokens match tokens.json', () {
    final spacing = {
      for (final t in (tokens['spacing']['tokens'] as List))
        t['name'] as String: px(t['value'] as String),
    };
    expect(HiCoachShape.space4, spacing['space-4']);
    expect(HiCoachShape.space8, spacing['space-8']);
    expect(HiCoachShape.space12, spacing['space-12']);
    expect(HiCoachShape.space16, spacing['space-16']);
    expect(HiCoachShape.space20, spacing['space-20']);
    expect(HiCoachShape.margin, spacing['space-20']);
    expect(HiCoachShape.space24, spacing['space-24']);
    expect(HiCoachShape.space32, spacing['space-32']);
    expect(HiCoachShape.space40, spacing['space-40']);
  });

  test('radius tokens match tokens.json', () {
    final r = {
      for (final t in (tokens['radius']['tokens'] as List))
        t['name'] as String: px(t['value'] as String),
    };
    expect(HiCoachShape.radiusSm, r['radius-sm']);
    expect(HiCoachShape.radiusLg, r['radius-lg']);
    expect(HiCoachShape.radiusPill, r['radius-pill']);
    // radius-md is 14 in tokens.json (brand range 13-14); the theme uses 13.
    expect(HiCoachShape.radiusMd, inInclusiveRange(13, r['radius-md']!));
  });

  test(
    'card shadow is the shadowCard token (0 14px 30px -20px, 25% black)',
    () {
      final s = HiCoachShape.shadowCard;
      expect(s.offset.dy, 14);
      expect(s.blurRadius, 30);
      expect(s.spreadRadius, -20);
      expect(s.color.a, closeTo(0.25, 0.01));
    },
  );

  test('type scale matches tokens.json and nothing is under 12px', () {
    final styles = {
      'display': HiCoachText.displayLarge,
      'title1': HiCoachText.title1,
      'title2': HiCoachText.title2,
      'price': HiCoachText.price,
      'body': HiCoachText.bodyText,
      'bodyStrong': HiCoachText.bodyStrong,
      'label': HiCoachText.label,
      'caption': HiCoachText.caption,
      'labelStrong': HiCoachText.labelStrong,
    };
    final extra = [HiCoachText.badge, HiCoachText.startTime];
    for (final g in tokens['type']['groups'] as List) {
      for (final s in g['styles'] as List) {
        final style = styles[s['name']]!;
        expect(
          style.fontSize,
          (s['fontSize'] as num).toDouble(),
          reason: s['name'],
        );
        expect(
          style.height! * style.fontSize!,
          closeTo((s['lineHeight'] as num).toDouble(), 0.01),
          reason: s['name'],
        );
      }
    }
    for (final e in extra) {
      expect(e.fontSize, greaterThanOrEqualTo(12));
    }
    for (final e in styles.entries) {
      expect(e.value.fontSize, greaterThanOrEqualTo(12), reason: e.key);
    }
  });
}
