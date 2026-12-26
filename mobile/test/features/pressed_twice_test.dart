import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_api.dart';
import '../support/parse_example.dart' show readExample;
import '../support/slow_answer.dart';
import 'auth/whatsapp_number_test.dart' as number;
import 'auth/your_name_test.dart' as name;
import 'settings/rates_test.dart' as rates;
import 'settings/settings_screen_test.dart' as settings;
import 'setup/setup_screens_test.dart' as setup;

const _tennis = '/api/v1/coach/sports/6f1d2c3a-0c55-4a8e-9d1e-2b7c5a9e1f01';
const _pickleball = '/api/v1/coach/sports/9a7c4e21-3b6d-4f0a-8e5c-1d2b3c4d5e02';
const _settings = '/api/v1/coach/settings';
const _hours = '/api/v1/coach/weekly_hours';
const _otherDate = '$_hours/other_dates/2027-02-01';

/// A second press while the first is still on its way sends nothing: students
/// would be told of a new rate twice, or a save that worked would end in a
/// refusal.
void main() {
  final saved = jsonReply;

  for (final (what, open, button, method, path)
      in <
        (String, Future<TestApp> Function(WidgetTester), Finder, String, String)
      >[
        (
          'a new rate',
          (t) async {
            final app = rates.ratesApp();
            await rates.askNinety(t, app);
            await t.tap(find.byKey(const ValueKey('applies-new_bookings')));
            await t.pumpAndSettle();
            return app;
          },
          find.text('Save new rate'),
          'PATCH',
          _tennis,
        ),
        (
          'group class rates',
          (t) async {
            final app = rates.ratesApp();
            await rates.openClassRates(t, app);
            return app;
          },
          find.text('Save rates'),
          'PUT',
          '$_tennis/class_rates',
        ),
        (
          'the distance charge',
          (t) async {
            final app = settings.settingsApp(
              replies: {
                ('PATCH', _settings): (_) =>
                    saved(200, settings.settingsWith()),
              },
            );
            await settings.openSettings(t, app);
            await t.tap(find.byKey(const ValueKey('rule-surcharges')));
            await t.pumpAndSettle();
            return app;
          },
          find.text('Save'),
          'PATCH',
          _settings,
        ),
        (
          'About you',
          (t) async {
            final app = settings.settingsApp(
              replies: {
                ('PATCH', _settings): (_) =>
                    saved(200, settings.settingsWith()),
              },
            );
            await settings.openSettings(t, app);
            await t.tap(find.byKey(const ValueKey('settings-about')));
            await t.pumpAndSettle();
            return app;
          },
          find.text('Save'),
          'PATCH',
          _settings,
        ),
        (
          'a first rate',
          (t) async {
            final app = setup.setupApp(
              replies: {
                ('PATCH', _pickleball): (_) =>
                    saved(200, readExample('coach_sports')),
              },
            );
            await setup.open(t, app, Routes.setupRate);
            await t.enterText(find.byType(TextField), '70');
            await t.pumpAndSettle(const Duration(milliseconds: 500));
            return app;
          },
          find.text('Save and continue'),
          'PATCH',
          _pickleball,
        ),
        (
          'a sport to add',
          (t) async {
            final app = setup.setupApp(
              replies: {
                ('POST', '/api/v1/coach/sports'): (_) =>
                    saved(201, readExample('coach_sports')),
              },
            );
            await setup.open(t, app, Routes.setupSport);
            return app;
          },
          find.text('Badminton'),
          'POST',
          '/api/v1/coach/sports',
        ),
        (
          'weekly hours',
          (t) async {
            final app = setup.setupApp(
              replies: {
                ('PUT', _hours): (_) =>
                    saved(200, readExample('coach_weekly_hours')),
              },
            );
            await setup.open(t, app, Routes.setupHours);
            return app;
          },
          find.text('Save and continue'),
          'PUT',
          _hours,
        ),
        (
          'the usual hours on a date',
          (t) async {
            final app = setup.setupApp(
              replies: {
                ('DELETE', _otherDate): (_) =>
                    saved(200, readExample('coach_weekly_hours')),
              },
            );
            await setup.open(t, app, Routes.setupHours);
            await t.scrollUntilVisible(
              find.text('Use usual hours'),
              200,
              scrollable: find.byType(Scrollable).first,
            );
            return app;
          },
          find.text('Use usual hours'),
          'DELETE',
          _otherDate,
        ),
        (
          'a WhatsApp number',
          (t) async {
            final app = number.numberApp();
            await app.pump(t);
            await t.enterText(find.byType(TextField), '8765 4321');
            return app;
          },
          find.text('Continue'),
          'PATCH',
          '/api/v1/me',
        ),
        (
          'a name',
          (t) async {
            final app = name.nameApp();
            await app.pump(t);
            await t.enterText(find.byType(TextField), 'Mei Tan');
            return app;
          },
          find.text('Continue'),
          'PATCH',
          '/api/v1/me',
        ),
      ]) {
    settings.testPhone('$what pressed twice is sent once', (t) async {
      final app = await open(t);
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      // The button's words can change while it sends, so press the place.
      final place = t.getCenter(button);
      final answer = slow(app);
      await t.tapAt(place);
      await t.pump();
      await t.tapAt(place);
      await t.pump();
      answer();
      await t.pumpAndSettle();
      expect(app.requestsTo(method, path), hasLength(1));
    });
  }
}
