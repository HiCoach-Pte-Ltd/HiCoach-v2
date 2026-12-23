// ignore_for_file: avoid_print, curly_braces_in_flow_control_structures, unnecessary_string_interpolations, dead_code, prefer_const_declarations, use_build_context_synchronously
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/coach_screens.dart';
import '../support/student_screens.dart';
import '../support/fake_api.dart';
import '../support/word_split.dart';
import '../features/home/large_text_test.dart' show testAt;
import '../features/students/students_screen_test.dart' show loadAppFonts;

final seen = <String>{};
void say(String s) {
  if (seen.add(s)) print('@@ $s');
}

List<SemanticsNode> taps(WidgetTester t) {
  final out = <SemanticsNode>[];
  void visit(SemanticsNode n) {
    if (!n.isMergedIntoParent) {
      final d = n.getSemanticsData();
      if (!d.flagsCollection.isHidden && d.hasAction(SemanticsAction.tap))
        out.add(n);
    }
    n.visitChildren((c) {
      visit(c);
      return true;
    });
  }

  visit(t.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
  return out;
}

String words(SemanticsNode n) {
  final d = n.getSemanticsData();
  return [
    d.label,
    d.tooltip,
  ].where((s) => s.isNotEmpty).join('/').replaceAll('\n', '; ');
}

void look(WidgetTester t, String where) {
  final e = t.takeException();
  if (e != null) say('EXC $where: ${e.toString().split('\n').first}');
  for (final w in brokenWords(t)) {
    say('SPLIT $where: $w');
  }
  for (final o in t.allRenderObjects) {
    if (o is RenderParagraph && o.attached && o.didExceedMaxLines)
      say('CUT $where: ${o.text.toPlainText()}');
  }
  for (final n in taps(t)) {
    if (words(n).isEmpty)
      say('NAME $where: ${n.getSemanticsData().flagsCollection}');
    if (n.isMergedIntoParent) continue;
    var r = MatrixUtils.transformRect(
      n.transform ?? Matrix4.identity(),
      n.rect,
    );
    final s = n.rect.size;
    if (s.height < 47.4 || s.width < 47.4)
      say(
        'SIZE $where: ${words(n)} ${s.width.toStringAsFixed(0)}x${s.height.toStringAsFixed(0)} $r',
      );
  }
}

void main() {
  const student = false;
  final screens = student ? studentScreens : coachScreens;
  const from = 18, to = 30;
  const deep = true;
  const text = 2.0;
  Future<TestApp> open(WidgetTester t, String route) async {
    final app = student ? studentApp() : coachApp();
    await (student ? openStudent(t, app, route) : openCoach(t, app, route));
    return app;
  }

  for (final (name, route)
      in screens.indexed
          .where((e) => e.$1 >= from && e.$1 < to)
          .map((e) => e.$2)) {
    var labels = <String>[];
    testAt(name, const Size(320, 9000), text, (t) async {
      await t.runAsync(loadAppFonts);
      final h = t.ensureSemantics();
      await open(t, route);
      look(t, name);
      final r = await textContrastGuideline.evaluate(t);
      if (!r.passed) say('CONTRAST $name: ${r.reason}');
      labels = {for (final n in taps(t)) words(n)}.toList();
      t.view.physicalSize = const Size(320, 568);
      await t.pumpAndSettle();
      look(t, '$name (568)');
      h.dispose();
    });
    if (deep) {
      testAt('$name deep', const Size(320, 9000), text, (t) async {
        await t.runAsync(loadAppFonts);
        final h = t.ensureSemantics();
        var days = 0;
        for (final l in labels) {
          if (RegExp(
            r'^(Home|Schedule|Students|Messages|Wallet|Lessons|Account|Back)',
          ).hasMatch(l))
            continue;
          if (RegExp(r'(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*,? ?\d')
                  .hasMatch(l) &&
              days++ > 1)
            continue;
          t.view.physicalSize = const Size(320, 9000);
          await t.pumpWidget(const SizedBox());
          try {
            await open(t, route);
          } catch (_) {}
          final hit = taps(t).where((n) => words(n) == l).toList();
          if (hit.isEmpty) continue;
          hit.first.owner!.performAction(hit.first.id, SemanticsAction.tap);
          try {
            await t.pumpAndSettle();
          } catch (_) {
            say('SETTLE $name > $l');
          }
          look(t, '$name > $l');
          t.view.physicalSize = const Size(320, 568);
          try {
            await t.pumpAndSettle();
          } catch (_) {}
          look(t, '$name > $l (568)');
        }
        t.takeException();
        h.dispose();
      });
    }
  }
}
