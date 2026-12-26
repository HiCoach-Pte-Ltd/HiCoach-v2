import 'dart:async';

import 'package:dio/dio.dart' show ResponseBody;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/core/widgets/radio_row.dart';
import 'package:hi_coach/core/widgets/segmented_control.dart';
import 'package:hi_coach/features/links/link_form_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../support/coach_examples.dart';
import '../support/fake_api.dart';
import 'links/group_class_test.dart'
    show classApp, openClassForm, twoSportClasses;
import 'links/links_test.dart' as links show open;
import 'links/links_test.dart' show linksApp, tapText, twoSportsReply, typeIn;
import 'packages/packages_test.dart' show openPackages, packagesApp, tapKey;
import 'schedule/schedule_support.dart' show testPhone;

Finder _key(String key) => find.byKey(ValueKey(key));

/// What the coach can still pick on the page, by its words.
Set<String> _canPick(WidgetTester t) {
  String words(Element e) => [
    for (final text
        in find
            .descendant(
              of: find.byElementPredicate((x) => x == e),
              matching: find.byType(Text),
            )
            .evaluate())
      (text.widget as Text).data ?? '',
  ].join(' ');
  return {
    for (final e in find.byWidgetPredicate((_) => true).evaluate())
      ...switch (e.widget) {
        final DropdownButton<Object?> d when d.onChanged != null => [words(e)],
        final SwitchListTile s when s.onChanged != null => [words(e)],
        final HcRadioRow r when r.onTap != null => [r.label],
        final ButtonStyleButton b when b.enabled => [words(e)],
        final HcSegmentedControl s => [
          for (final one in s.segments)
            if (one.enabled) one.label,
        ],
        _ => const <String>[],
      },
    // An icon alone (Back, a tab) picks nothing, and which form to look at is
    // no part of what is sent.
  }..removeAll(const ['', 'Lesson', 'Group class', 'Package']);
}

/// After a refusal, or an answer that is lost, the form has to say what was
/// sent. So nothing on it can be picked while it is on its way.
void main() {
  // Each form: how it is filled in, its button, what it sends, and some of
  // what can be picked on it.
  final forms =
      <
        String,
        (Future<TestApp> Function(WidgetTester), Finder, String, Set<String>)
      >{
        'a lesson': (
          (t) async {
            final app = await links.open(
              t,
              linksApp(reply: twoSportsReply),
              Routes.lessonLink,
            );
            await tapText(t, 'New student');
            await typeIn(t, 'Place', 'Condo court');
            return app;
          },
          find.text('Send lesson link'),
          'lesson_links',
          {'Change', 'You enter it', 'Leave it to the student', 'You'},
        ),
        'a class': (
          (t) async {
            final app = await openClassForm(
              t,
              classApp(reply: twoSportClasses),
            );
            await tapText(t, 'Repeats');
            await tapText(t, 'No end date');
            await tapText(t, 'OK');
            await typeIn(t, 'Place', 'Condo court');
            return app;
          },
          find.text('Create class link'),
          'group_classes',
          {'Remove the end date', 'Anyone', 'Only people with the link'},
        ),
        'a package': (
          (t) async {
            final app = packagesApp();
            await openPackages(t, app);
            await tapKey(t, 'packages-send');
            await tapKey(t, 'send-student-new');
            return app;
          },
          _key('send-package'),
          'package_links',
          {'New student'},
        ),
        'a promo code': (
          (t) async {
            final app = TestApp(
              token: 'tok',
              now: DateTime.utc(2026, 12, 12, 0, 45),
              reply: (o) => switch (coachExample(o)) {
                null => errorReply(404, 'not_found'),
                final json => jsonReply(200, json),
              },
            );
            await app.pump(t);
            app.container.read(routerProvider).go(Routes.settingsPromoCodes);
            await t.pumpAndSettle();
            await tapKey(t, 'promo-add');
            for (final (box, words) in [
              ('promo-code', 'SUMMER10'),
              ('promo-value', '50'),
            ]) {
              await t.enterText(
                find.descendant(
                  of: _key(box),
                  matching: find.byType(TextField),
                ),
                words,
              );
            }
            await t.pumpAndSettle();
            await tapText(t, 'No last day');
            await tapText(t, 'OK');
            return app;
          },
          _key('promo-save'),
          'promo_codes',
          {'Remove the last day', 'A percentage off'},
        ),
      };
  for (final MapEntry(key: name, value: (open, button, path, some))
      in forms.entries) {
    testPhone('while $name is sent nothing on the form can be picked', (
      t,
    ) async {
      final app = await open(t);
      final before = _canPick(t);
      expect(before, containsAll(some));
      final reply = app.adapter.reply;
      final answer = Completer<ResponseBody>();
      app.adapter.reply = (o) => o.method == 'POST' && o.path.endsWith('/$path')
          ? answer.future
          : reply(o);
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pump(const Duration(milliseconds: 400));
      expect(_canPick(t), isEmpty);
      answer.complete(errorReply(422, 'no'));
      await t.pumpAndSettle();
      expect(find.text('test message for no'), findsOneWidget);
      expect(_canPick(t), before);
    });
  }

  // One sport for both forms, and each can be looked at while the other is
  // sent.
  for (final (name, other) in [
    ('a lesson', 'Group class'),
    ('a class', 'Lesson'),
  ]) {
    testPhone('while $name is sent its sport stays, on $other too', (t) async {
      final (open, button, path, _) = forms[name]!;
      final app = await open(t);
      final reply = app.adapter.reply;
      final answer = Completer<ResponseBody>();
      app.adapter.reply = (o) => o.method == 'POST' && o.path.endsWith('/$path')
          ? answer.future
          : reply(o);
      bool sportIsOn() =>
          t
              .widget<DropdownButton<String>>(
                find.byType(DropdownButton<String>),
              )
              .onChanged !=
          null;
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pump(const Duration(milliseconds: 400));
      expect(app.requestsTo('POST', '/api/v1/coach/$path'), hasLength(1));
      await t.scrollUntilVisible(
        find.text(other),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.text(other));
      await t.pumpAndSettle();
      expect(sportIsOn(), isFalse);
      answer.complete(errorReply(422, 'no'));
      await t.pumpAndSettle();
      expect(sportIsOn(), isTrue);
    });
  }

  testPhone('while a promo code is saved its button says so', (t) async {
    final (open, button, path, _) = forms['a promo code']!;
    final app = await open(t);
    final reply = app.adapter.reply;
    final answer = Completer<ResponseBody>();
    app.adapter.reply = (o) => o.method == 'POST' && o.path.endsWith('/$path')
        ? answer.future
        : reply(o);
    Finder says(String words) =>
        find.descendant(of: button, matching: find.text(words));
    expect(says('Save code'), findsOneWidget);
    await t.tap(button);
    await t.pump(const Duration(milliseconds: 400));
    expect(says('Saving…'), findsOneWidget);
    answer.complete(errorReply(422, 'no'));
    await t.pumpAndSettle();
    expect(says('Save code'), findsOneWidget);
  });

  // Read and heard, as docs/brand.md has it: Grey words, and "dimmed".
  testPhone('while a class is sent what is off is Grey and said to be off', (
    t,
  ) async {
    final (open, button, path, _) = forms['a class']!;
    final app = await open(t);
    final reply = app.adapter.reply;
    final answer = Completer<ResponseBody>();
    app.adapter.reply = (o) => o.method == 'POST' && o.path.endsWith('/$path')
        ? answer.future
        : reply(o);
    final length = find.ancestor(
      of: find.text('Length'),
      matching: find.byType(LinkDropdown<int>),
    );
    final box = find.descendant(
      of: length,
      matching: find.byType(DropdownButtonFormField<int>),
    );
    final end = find.widgetWithText(TextButton, 'Remove the end date');
    Color? colour(Finder words) =>
        t.renderObject<RenderParagraph>(words).text.style?.color;
    void looks({required Color words, required Color link, required bool on}) {
      expect(
        colour(find.descendant(of: box, matching: find.byType(RichText)).first),
        words,
      );
      expect(
        colour(find.descendant(of: end, matching: find.byType(RichText))),
        link,
      );
      expect(
        t.getSemantics(box),
        isSemantics(
          label: 'Length\n1 h',
          hasEnabledState: true,
          isEnabled: on,
          hasTapAction: on,
        ),
      );
    }

    const c = HiCoachColors.brand;
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    looks(words: c.ink, link: c.emerald700, on: true);
    await t.tap(button);
    await t.pump();
    // The link's colour fades.
    await t.pump(const Duration(milliseconds: 400));
    looks(words: c.grey, link: c.grey, on: false);
    answer.complete(errorReply(422, 'no'));
    await t.pumpAndSettle();
    looks(words: c.ink, link: c.emerald700, on: true);
  });
}
