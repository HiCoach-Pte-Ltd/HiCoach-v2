import 'dart:async';

import 'package:dio/dio.dart' show RequestOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/api/api_error.dart' show unreadableAnswer;
import 'package:material_ui/material_ui.dart';

import '../support/coach_examples.dart';
import '../support/fake_api.dart';
import '../support/parse_example.dart' show readExample;
import 'lesson/cancel_sheet_test.dart' show previewByReason, priya;
import 'lesson/lesson_support.dart' show pumpLesson;
import 'lesson/refund_test.dart' show taught;
import 'lesson/reschedule_screen_test.dart' show openPicker;
import 'lesson/weather_sheet_test.dart' show marcus, nineTwenty;
import 'links/links_test.dart' as links show open;
import 'links/links_test.dart' show inviteJson, linksApp, tapText, typeIn;
import 'packages/packages_test.dart' as packages;
import 'schedule/schedule_support.dart' show testPhone;
import 'settings/rates_test.dart' as rates;

final _code =
    ((readExample('coach_promo_codes')! as Map)['codes'] as List).first['id']
        as String;
const _id = '0b8a1c5e-9f7d-4f0e-8d55-2f6f1b1c9a01';

/// A coach's app at [route], where the examples are the server's answers,
/// each put right by [change] first.
Future<TestApp> _open(
  WidgetTester t,
  String route, [
  void Function(Map<String, dynamic> json)? change,
]) async {
  final app = TestApp(
    token: 'tok',
    now: DateTime.utc(2026, 12, 12, 0, 45),
    reply: (o) {
      if (o.path == '/api/v1/coach/invited_students') {
        return jsonReply(200, inviteJson());
      }
      final json = coachExample(o);
      if (json == null) return errorReply(404, 'not_found');
      change?.call(json as Map<String, dynamic>);
      return jsonReply(200, json);
    },
  );
  await app.pump(t);
  app.container.read(routerProvider).go(route);
  await t.pumpAndSettle();
  return app;
}

Finder _key(String key) => find.byKey(ValueKey(key));

/// The question's own button.
Finder _answer(String words) =>
    find.descendant(of: find.byType(AlertDialog), matching: find.text(words));

/// A coach's buttons, when the server says no and when its answer can't be
/// read. (With no signal: coach_no_signal_test.dart.)
void main() {
  // Each button: how its screen opens, what is tapped to get to it, itself,
  // and what it sends.
  final buttons =
      <
        String,
        (
          Future<TestApp> Function(WidgetTester),
          List<String>,
          Finder,
          String,
          String,
        )
      >{
        "Message on a student's card": (
          (t) => _open(t, Routes.students),
          [],
          find.text('Message').first,
          'POST',
          'conversations',
        ),
        'Message in Stats': (
          (t) => _open(t, Routes.stats),
          [],
          find.text('Message').first,
          'POST',
          'conversations',
        ),
        "Show more on a student's page": (
          (t) => _open(t, Routes.student(_id), (j) {
            if (j['history'] case final Map<String, dynamic> h) {
              h['next_page'] = 2;
            }
          }),
          [],
          find.text('Show more'),
          'GET',
          'history',
        ),
        'Show more withdrawals': (
          (t) => _open(t, Routes.wallet, (j) {
            if (j.containsKey('withdrawals_next_page')) {
              j['withdrawals_next_page'] = 2;
            }
          }),
          [],
          _key('withdrawals-more'),
          'GET',
          'withdrawals',
        ),
        'more reviews': (
          (t) => _open(t, Routes.settingsReviews, (j) {
            if (j.containsKey('reviews')) j['next_page'] = 2;
          }),
          [],
          _key('reviews-older'),
          'GET',
          'reviews',
        ),
        'a bank account': (
          (t) async {
            final app = await _open(t, Routes.settingsBankAccount);
            await t.tap(_key('bank-account-bank'));
            await t.pumpAndSettle();
            await t.tap(find.text('DBS / POSB').last);
            await t.pumpAndSettle();
            await t.enterText(
              find.descendant(
                of: _key('bank-account-number'),
                matching: find.byType(TextField),
              ),
              '0031234567',
            );
            await t.enterText(
              find.descendant(
                of: _key('bank-account-name'),
                matching: find.byType(TextField),
              ),
              'Tan Mei',
            );
            await t.pump();
            return app;
          },
          ['Save'],
          find.text('Replace'),
          'PUT',
          'bank_account',
        ),
        'a new package, checked': (
          (t) async {
            final app = packages.packagesApp();
            await packages.openNew(t, app);
            await packages.tapKey(t, 'package-hours-10');
            await t.enterText(packages.box('package-price'), '750');
            // The price's own check, as it is typed.
            await t.pump(const Duration(seconds: 1));
            return app;
          },
          [],
          find.text('Continue'),
          'GET',
          'packages/preview',
        ),
        'a new package': (
          (t) async {
            final app = packages.packagesApp();
            await packages.openNew(t, app);
            await packages.tapKey(t, 'package-hours-10');
            await t.enterText(packages.box('package-price'), '750');
            await packages.tapText(t, 'Continue');
            return app;
          },
          [],
          find.text('Add package'),
          'POST',
          'packages',
        ),
        'a new rate, checked': (
          (t) async {
            final app = rates.ratesApp();
            await rates.askNinety(t, app);
            await t.enterText(rates.rateBox(), '95');
            await t.pumpAndSettle();
            return app;
          },
          [],
          find.text('Continue'),
          'GET',
          'price_change',
        ),
        'class rates removed': (
          (t) async {
            final app = rates.ratesApp();
            await rates.openClassRates(t, app);
            return app;
          },
          ['Remove these rates'],
          find.text('Remove'),
          'PUT',
          'class_rates',
        ),
        'a student to invite': (
          (t) async {
            final app = await _open(t, Routes.invite);
            await typeIn(t, 'Name', 'Mei');
            await typeIn(t, 'Mobile', '91234567');
            return app;
          },
          [],
          find.text('Add student'),
          'POST',
          'invited_students',
        ),
        'the booking page address': (
          (t) async {
            final app = await _open(t, Routes.invite);
            await tapText(t, 'Change');
            return app;
          },
          [],
          find.text('Save'),
          'PATCH',
          'booking_page',
        ),
        'a promo code stopped': (
          (t) => _open(t, Routes.settingsPromoCodes),
          ['Stop code'],
          _answer('Stop code'),
          'DELETE',
          'promo_codes/$_code',
        ),
        'Custom times': (
          (t) => _open(t, Routes.settings),
          [],
          _key('rule-custom-times'),
          'PATCH',
          'settings',
        ),
        'Find a coach': (
          (t) => _open(t, Routes.settings),
          [],
          _key('setting-in_find_a_coach'),
          'PATCH',
          'settings',
        ),
        'a tag': (
          (t) => _open(t, Routes.settings),
          [],
          _key('tag-kid_friendly'),
          'PATCH',
          'settings',
        ),
        'About you': (
          (t) async {
            final app = await _open(t, Routes.settings);
            await tapText(t, 'About you');
            return app;
          },
          [],
          find.text('Save'),
          'PATCH',
          'settings',
        ),
        'the notice for a booking': (
          (t) async {
            final app = await _open(t, Routes.settings);
            await tapText(t, 'Minimum booking notice');
            return app;
          },
          [],
          find.text('2 hours'),
          'PATCH',
          'settings',
        ),
        'Skip weeks': (
          (t) async {
            final app = await pumpLesson(t);
            await tapText(t, 'Skip a week');
            return app;
          },
          ['Sat 19 Dec'],
          find.textContaining('Skip Sat'),
          'POST',
          'skipped_weeks',
        ),
        'Give credit back': (
          (t) => pumpLesson(t, change: taught),
          ['Give credit back'],
          find.text('Give back 1 h'),
          'POST',
          'waiver',
        ),
        'a new time': (
          (t) => openPicker(t),
          ['9:00 am'],
          find.text('Send Sun 13 Dec, 9:00 am to Lisa'),
          'POST',
          'reschedule_requests',
        ),
        'Weather stop': (
          (t) => pumpLesson(t, now: nineTwenty, change: marcus),
          ['Weather stop', '9:20 am'],
          find.text('Weather stop at 9:20 am'),
          'POST',
          'weather_report',
        ),
        'Cancel lesson': (
          (t) => pumpLesson(t, change: priya, previewReply: previewByReason),
          ['Cancel', 'Sick'],
          find.text('Cancel lesson'),
          'POST',
          'cancellation',
        ),
        'a lesson link': (
          (t) async {
            final app = await links.open(t, linksApp(), Routes.lessonLink);
            await tapText(t, 'Lisa Moh');
            await typeIn(t, 'Place', 'Condo court');
            return app;
          },
          [],
          find.text('Send lesson link'),
          'POST',
          'lesson_links',
        ),
        'a photo removed': (
          (t) => _open(t, Routes.setupPhoto),
          ['Remove photo'],
          _answer('Remove photo'),
          'DELETE',
          'photo',
        ),
        'a video removed': (
          (t) => _open(t, Routes.setupPhoto),
          ['Remove video'],
          _answer('Remove video'),
          'DELETE',
          'video',
        ),
        'a sport to teach': (
          (t) => _open(t, Routes.setupSport),
          [],
          find.text('Badminton'),
          'POST',
          'sports',
        ),
      };

  // The other buttons that are off while it is sent. A question that closed
  // leaves the one that asked it. "Save" has a spinner for its words then.
  const off = {
    'a bank account': ['Save'],
    'class rates removed': ['Remove these rates'],
    'a promo code stopped': ['Stop code'],
    'a photo removed': ['Remove photo', 'Change photo'],
    'a video removed': ['Remove video', 'Replace video'],
    'Cancel lesson': ['Keep the lesson'],
    'Skip weeks': ['Go back'],
    'Weather stop': ['Go back'],
  };

  for (final MapEntry(key: name, value: (open, steps, button, method, path))
      in buttons.entries) {
    testPhone('$name: a second tap sends nothing, why it failed is said, and '
        'the button works again', (t) async {
      final app = await open(t);
      final reply = app.adapter.reply;
      final sent = <RequestOptions>[];
      late Completer<void> gate;
      app.adapter.reply = (o) {
        if (o.method != method ||
            !o.path.endsWith('/$path') ||
            (method == 'GET' && o.queryParameters.isEmpty)) {
          return reply(o);
        }
        sent.add(o);
        final answer = sent.length == 1
            ? errorReply(422, 'no')
            : jsonReply(200, <String, Object?>{});
        return gate.future.then((_) => answer);
      };

      /// Presses it, twice when [twice], then lets the server answer.
      Future<void> press({bool twice = false}) async {
        gate = Completer();
        for (final step in steps) {
          if (button.evaluate().isEmpty &&
              find.text(step).evaluate().isNotEmpty) {
            await tapText(t, step);
          }
        }
        await t.ensureVisible(button);
        await t.pumpAndSettle();
        final at = t.getCenter(button);
        await t.tapAt(at);
        await t.pump(const Duration(milliseconds: 400));
        if (twice) {
          await t.tapAt(at);
          await t.pump(const Duration(milliseconds: 400));
          // Nor can the coach go back as if it was not sent, or be asked
          // the same question again.
          for (final words in off[name] ?? const <String>[]) {
            final buttons = find.ancestor(
              of: words == 'Save'
                  ? find.byType(CircularProgressIndicator)
                  : find.text(words),
              matching: find.bySubtype<ButtonStyleButton>(),
            );
            expect(buttons, findsWidgets, reason: words);
            for (final b in t.widgetList<ButtonStyleButton>(buttons)) {
              expect(b.enabled, isFalse, reason: words);
            }
          }
        }
        gate.complete();
        await t.pumpAndSettle();
      }

      await press(twice: true);
      expect(sent, hasLength(1));
      expect(find.text('test message for no'), findsOneWidget);
      // The words at the foot go, and what they covered can be pressed.
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      await press();
      expect(sent, hasLength(2));
      expect(sent.last.data, sent.first.data);
      expect(find.text(unreadableAnswer), findsOneWidget);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      await press();
      expect(sent, hasLength(3));
      expect(t.takeException(), isNull);
    });
  }
}
