import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/core/widgets/side_menu.dart';
import 'package:hi_coach/features/settings/settings_models.dart';
import 'package:material_ui/material_ui.dart'
    show
        CheckboxListTile,
        Scrollable,
        Size,
        SwitchListTile,
        TextField,
        ValueKey;

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart' show slow;
import '../../support/slow_sheet.dart';
import '../links/links_test.dart' show FakeSharing;

/// Sat 12 Dec 2026, 8:45 am Singapore time, as an instant.
final _saturdayMorning = DateTime.utc(2026, 12, 12, 0, 45);

/// The settings example with [settings] and [lines] changed.
Map<String, dynamic> settingsWith({
  Map<String, Object?> settings = const {},
  Map<String, String> lines = const {},
}) {
  final json = readExample('coach_settings')! as Map<String, dynamic>;
  (json['settings'] as Map<String, dynamic>).addAll(settings);
  (json['lines'] as Map<String, dynamic>).addAll(lines);
  return json;
}

/// A signed-in coach on Home: the examples answer, and any of [replies] (by
/// method and path) answers instead.
TestApp settingsApp({
  Map<(String, String), ResponseBody Function(RequestOptions)> replies =
      const {},
  Sharing? sharing,
}) => TestApp(
  token: 'tok',
  overrides: [if (sharing != null) sharingProvider.overrideWithValue(sharing)],
  now: _saturdayMorning,
  reply: (o) {
    final own = replies[(o.method, o.path)];
    if (own != null) return own(o);
    return switch ((o.method, o.path)) {
      (_, '/api/v1/me') => jsonReply(200, {'user': userJson()}),
      ('DELETE', '/api/v1/session') => ResponseBody.fromString('', 204),
      ('GET', '/api/v1/coach/home') => jsonReply(
        200,
        readExample('coach_home'),
      ),
      ('GET', '/api/v1/coach/requests') => jsonReply(200, {
        'requests': <Object?>[],
      }),
      ('GET', '/api/v1/coach/settings') => jsonReply(200, settingsWith()),
      ('GET', '/api/v1/coach/setup') => jsonReply(
        200,
        readExample('coach_setup'),
      ),
      ('GET', '/api/v1/coach/weekly_hours') => jsonReply(
        200,
        readExample('coach_weekly_hours'),
      ),
      _ => errorReply(404, 'not_found'),
    };
  },
);

/// Opens Settings from the photo at the top of Home.
Future<void> openSettings(WidgetTester t, TestApp app) async {
  await app.pump(t);
  await t.tap(find.byKey(const ValueKey('home-profile')));
  await t.pumpAndSettle();
}

void testPhone(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await body(t);
  });
}

/// Scrolls Settings until [target], at the foot of the list, is built and
/// on screen.
Future<void> scrollTo(WidgetTester t, Finder target) async {
  await t.scrollUntilVisible(
    target,
    300,
    scrollable: find.byType(Scrollable).last,
  );
  await t.pumpAndSettle();
}

Map<String, dynamic>? patchSent(TestApp app) =>
    app.requestsTo('PATCH', '/api/v1/coach/settings').lastOrNull?.data
        as Map<String, dynamic>?;

void main() {
  test('the example parses, with the choice in use marked', () {
    final s = CoachSettings.fromJson(settingsWith());
    expect(selectedLabel(s.cancellation), '24 hours before');
    expect(s.nightBefore, isFalse);
    expect(selectedLabel(s.minimumNotice), 'None');
    expect(selectedLabel(s.travel), '15 minutes');
    expect(selectedLabel(s.weatherStep), '15 minutes');
    expect(selectedLabel(s.rescheduleTimes), 'No limit');
    expect(
      [
        for (final t in s.tags)
          if (t.selected) t.tag,
      ],
      ['balls_provided', 'kid_friendly'],
    );
    expect(s.surchargeTiers.map((t) => t.label), [
      '5 km: +S\$30',
      '10 km: +S\$40',
    ]);

    final night = CoachSettings.fromJson(
      settingsWith(
        settings: {
          'cancellation_window_hours': null,
          'cancellation_night_before': '20:00',
        },
      ),
    );
    expect(night.nightBefore, isTrue);
    expect(selectedLabel(night.cancellation), '8 pm the night before');
  });

  testPhone('until they are verified, a coach reads how to get the mark, and '
      'it opens a WhatsApp chat with HiCoach', (t) async {
    final sharing = FakeSharing();
    await openSettings(t, settingsApp(sharing: sharing));
    final row = find.byKey(const ValueKey('settings-get-checked'));
    await t.ensureVisible(row);
    await t.pumpAndSettle();
    expect(find.text('Get the Verified Coach mark'), findsOneWidget);
    expect(find.textContaining('never on WhatsApp.'), findsOneWidget);
    await t.tap(row);
    await t.pumpAndSettle();
    final uri = sharing.opened.single;
    expect((uri.host, uri.path), ('wa.me', '/6597375966'));
    expect(
      uri.queryParameters['text'],
      startsWith("Hi HiCoach, I'd like to get the Verified Coach mark."),
    );
  });

  testPhone('a verified coach has no row about the mark', (t) async {
    await openSettings(
      t,
      settingsApp(
        replies: {
          ('GET', '/api/v1/coach/settings'): (_) =>
              jsonReply(200, settingsWith()..['get_checked'] = null),
        },
      ),
    );
    expect(find.byKey(const ValueKey('settings-reviews')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-get-checked')), findsNothing);
  });

  testPhone('help, the terms and the privacy policy open on hicoach.app', (
    t,
  ) async {
    final sharing = FakeSharing();
    await openSettings(t, settingsApp(sharing: sharing));
    for (final name in ['help', 'terms', 'privacy']) {
      final row = find.byKey(ValueKey('settings-$name'));
      await scrollTo(t, row);
      await t.tap(row);
      await t.pumpAndSettle();
    }
    expect(sharing.opened.map((uri) => '$uri'), [
      'https://hicoach.app/support',
      'https://hicoach.app/terms',
      'https://hicoach.app/privacy',
    ]);
  });

  testPhone('once a start is picked, the row gives only the charges', (
    t,
  ) async {
    await openSettings(
      t,
      settingsApp(
        replies: {
          ('GET', '/api/v1/coach/settings'): (_) => jsonReply(
            200,
            settingsWith(settings: {'trips_start_place_id': 'place-1'}),
          ),
        },
      ),
    );
    expect(find.text('5 km: +S\$30, 10 km: +S\$40'), findsOneWidget);
  });

  testPhone('the photo on Home opens Your profile and settings', (t) async {
    final app = settingsApp();
    await openSettings(t, app);
    expect(find.text('Your profile and settings'), findsOneWidget);
    expect(find.text('Mei Tan'), findsNWidgets(2));
    for (final row in [
      'Photo and showcase video',
      'Sports and rates',
      'Weekly hours',
      'Invite students',
    ]) {
      expect(find.text(row), findsOneWidget);
    }
    expect(find.text('24 hours before'), findsOneWidget);
    expect(find.text('No limit'), findsOneWidget);
    expect(
      find.text(
        '5 km: +S\$30, 10 km: +S\$40. '
        'Not charged until you pick where your trips start',
      ),
      findsOneWidget,
    );
    final ticked = [
      for (final tile in t.widgetList<CheckboxListTile>(
        find.byType(CheckboxListTile),
      ))
        if (tile.value ?? false) (tile.key! as ValueKey<String>).value,
    ];
    expect(ticked, ['tag-balls_provided', 'tag-kid_friendly']);
    await scrollTo(t, find.text('Sign out'));
    expect(find.text('Sign out'), findsOneWidget);
  });

  testPhone('Chat replies says what students see about how fast the coach '
      'answers', (t) async {
    await openSettings(t, settingsApp());
    expect(find.text('Chat replies'), findsOneWidget);
    expect(
      find.text(
        "Students see how fast you usually reply once you've answered 5 "
        'messages. 10 pm to 10 am is not counted.',
      ),
      findsOneWidget,
    );
  });

  testPhone('Chat replies shows the line students see once there is one', (
    t,
  ) async {
    final app = settingsApp(
      replies: {
        ('GET', '/api/v1/coach/settings'): (_) => jsonReply(
          200,
          settingsWith()..['response_time'] = 'Usually replies within 1 hour',
        ),
      },
    );
    await openSettings(t, app);
    expect(
      find.text(
        'Students see "Usually replies within 1 hour" on your booking page '
        'and in chat. 10 pm to 10 am is not counted.',
      ),
      findsOneWidget,
    );
  });

  testPhone('a rule saves as soon as a choice is picked, and shows its '
      'sentence', (t) async {
    final app = settingsApp(
      replies: {
        ('PATCH', '/api/v1/coach/settings'): (_) => jsonReply(
          200,
          settingsWith(
            settings: {'minimum_notice_hours': 2},
            lines: {
              'minimum_notice':
                  'Students can book a time that starts 2 hours or more '
                  'from now.',
            },
          ),
        ),
      },
    );
    await openSettings(t, app);
    await t.tap(find.byKey(const ValueKey('rule-minimumNotice')));
    await t.pumpAndSettle();
    expect(
      find.text('How soon before a lesson can students book it?'),
      findsOneWidget,
    );
    await t.tap(find.byKey(const ValueKey('choice-2 hours')));
    await t.pumpAndSettle();
    expect(patchSent(app), {'minimum_notice_hours': 2});
    expect(
      find.text(
        'Students can book a time that starts 2 hours or more from now.',
      ),
      findsOneWidget,
    );
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    // The row shows the new choice.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('rule-minimumNotice')),
        matching: find.text('2 hours'),
      ),
      findsOneWidget,
    );
  });

  testPhone('the cancellation window is hours before, or a time the night '
      'before', (t) async {
    final app = settingsApp(
      replies: {
        ('PATCH', '/api/v1/coach/settings'): (_) => jsonReply(
          200,
          settingsWith(
            settings: {
              'cancellation_window_hours': null,
              'cancellation_night_before': '20:00',
            },
          ),
        ),
      },
    );
    await openSettings(t, app);
    await t.tap(find.byKey(const ValueKey('rule-cancellation')));
    await t.pumpAndSettle();
    expect(find.text('72 hours before'), findsOneWidget);
    expect(find.text('8 pm the night before'), findsNothing);
    await t.tap(find.text('The night before'));
    await t.pumpAndSettle();
    expect(find.text('72 hours before'), findsNothing);
    await t.tap(find.text('8 pm the night before'));
    await t.pumpAndSettle();
    expect(patchSent(app), {'cancellation_night_before': '20:00'});
  });

  testPhone('a refused choice shows the message and keeps the old one', (
    t,
  ) async {
    final app = settingsApp(
      replies: {
        ('PATCH', '/api/v1/coach/settings'): (_) =>
            errorReply(422, 'invalid_setting'),
      },
    );
    await openSettings(t, app);
    await t.tap(find.byKey(const ValueKey('rule-rescheduleTimes')));
    await t.pumpAndSettle();
    await t.tap(find.text('No reschedules'));
    await t.pumpAndSettle();
    expect(patchSent(app), {'reschedule_times_limit': 0});
    expect(find.text('test message for invalid_setting'), findsOneWidget);
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(find.text('No limit'), findsOneWidget);
  });

  testPhone('a refused choice is said on Settings once its sheet is closed', (
    t,
  ) async {
    final app = settingsApp(
      replies: {
        ('PATCH', '/api/v1/coach/settings'): (_) =>
            errorReply(422, 'invalid_setting'),
      },
    );
    await openSettings(t, app);
    await t.tap(find.byKey(const ValueKey('rule-cancellation')));
    await t.pumpAndSettle();
    await closeSheetBeforeAnswer(t, app, find.text('12 hours before'));
    expect(find.text('test message for invalid_setting'), findsOneWidget);
    expect(find.byKey(const ValueKey('rule-cancellation')), findsOneWidget);
  });

  // Spec, "A custom time, 11 Dec 2026": the switch starts on.
  testPhone('custom times are switched off and on, with the line under the '
      'switch from the answer', (t) async {
    const offLine = 'Students pick from the times in your weekly hours.';
    var on = true;
    final app = settingsApp(
      replies: {
        ('PATCH', '/api/v1/coach/settings'): (o) {
          on = (o.data as Map)['custom_times'] as bool;
          return jsonReply(
            200,
            settingsWith(
              settings: {'custom_times': on},
              lines: on ? const {} : const {'custom_times': offLine},
            ),
          );
        },
      },
    );
    await openSettings(t, app);
    final tile = find.byKey(const ValueKey('rule-custom-times'));
    await t.scrollUntilVisible(tile, 200);
    await t.ensureVisible(tile);
    await t.pumpAndSettle();
    expect(t.widget<SwitchListTile>(tile).value, isTrue);
    expect(
      find.text(
        'Students can ask for a time of their own, even outside your weekly '
        'hours. You accept or decline it.',
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('^Custom times')), findsOneWidget);

    await t.tap(tile);
    await t.pumpAndSettle();
    expect(patchSent(app), {'custom_times': false});
    expect(t.widget<SwitchListTile>(tile).value, isFalse);
    expect(find.text(offLine), findsOneWidget);

    await t.tap(tile);
    await t.pumpAndSettle();
    expect(patchSent(app), {'custom_times': true});
    expect(t.widget<SwitchListTile>(tile).value, isTrue);
  });

  testPhone('a custom times switch that is refused shows why and stays as it '
      'was', (t) async {
    final app = settingsApp(
      replies: {
        ('PATCH', '/api/v1/coach/settings'): (_) =>
            errorReply(422, 'invalid_setting'),
      },
    );
    await openSettings(t, app);
    final tile = find.byKey(const ValueKey('rule-custom-times'));
    await t.scrollUntilVisible(tile, 200);
    await t.ensureVisible(tile);
    await t.pumpAndSettle();
    await t.tap(tile);
    await t.pumpAndSettle();
    expect(find.text('test message for invalid_setting'), findsOneWidget);
    expect(t.widget<SwitchListTile>(tile).value, isTrue);
  });

  for (final key in ['tag-kid_friendly', 'setting-in_find_a_coach']) {
    testPhone('$key that is refused shows why and stays on', (t) async {
      final app = settingsApp(
        replies: {
          ('PATCH', '/api/v1/coach/settings'): (_) =>
              errorReply(422, 'invalid_setting'),
        },
      );
      await openSettings(t, app);
      final tile = find.byKey(ValueKey(key));
      await scrollTo(t, tile);
      await t.tap(tile);
      await t.pumpAndSettle();
      expect(find.text('test message for invalid_setting'), findsOneWidget);
      expect(switch (t.widget(tile)) {
        CheckboxListTile(:final value) => value,
        SwitchListTile(:final value) => value,
        _ => null,
      }, isTrue);
    });
  }

  testPhone('ticking a tag sends every tag ticked', (t) async {
    final app = settingsApp(
      replies: {
        ('PATCH', '/api/v1/coach/settings'): (_) => jsonReply(
          200,
          settingsWith(
            settings: {
              'tags': ['balls_provided', 'kid_friendly', 'court_provided'],
            },
          ),
        ),
      },
    );
    await openSettings(t, app);
    // The tags are the last list on the page, below the fold.
    await scrollTo(t, find.byKey(const ValueKey('tag-kid_friendly')));
    await t.tap(find.byKey(const ValueKey('tag-court_provided')));
    await t.pumpAndSettle();
    expect(patchSent(app), {
      'tags': ['balls_provided', 'kid_friendly', 'court_provided'],
    });
    await t.tap(find.byKey(const ValueKey('tag-kid_friendly')));
    await t.pumpAndSettle();
    expect(patchSent(app), {
      'tags': ['balls_provided', 'court_provided'],
    });
  });

  group('About you', () {
    const words = 'Junior squads since 2012.\n\nI play on clay.';
    Finder box() => find.descendant(
      of: find.byKey(const ValueKey('about-words')),
      matching: find.byType(TextField),
    );
    Future<TestApp> open(
      WidgetTester t, {
      String? about,
      ResponseBody Function(RequestOptions)? patch,
    }) async {
      final app = settingsApp(
        replies: {
          ('GET', '/api/v1/coach/settings'): (_) =>
              jsonReply(200, settingsWith(settings: {'about': about})),
          ('PATCH', '/api/v1/coach/settings'):
              patch ??
              (o) => jsonReply(
                200,
                settingsWith(settings: {'about': (o.data as Map)['about']}),
              ),
        },
      );
      await openSettings(t, app);
      await t.tap(find.byKey(const ValueKey('settings-about')));
      await t.pumpAndSettle();
      return app;
    }

    testPhone('a coach with none writes it, and the row then says so', (
      t,
    ) async {
      final app = await open(t);
      expect(find.text('Not written yet'), findsOneWidget);
      await t.enterText(box(), words);
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(patchSent(app), {'about': words});
      expect(find.text('About you saved.'), findsOneWidget);
      expect(box(), findsNothing);
      expect(find.text('What your booking page says about you'), findsOne);
    });

    testPhone('a coach who has one reads it there and can empty it', (t) async {
      final app = await open(t, about: words);
      expect(t.widget<TextField>(box()).controller!.text, words);
      await t.enterText(box(), '');
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(patchSent(app), {'about': ''});
    });

    testPhone('a refusal shows in the sheet, and the words stay', (t) async {
      await open(t, patch: (_) => errorReply(422, 'invalid_setting'));
      await t.enterText(box(), words);
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(find.text('test message for invalid_setting'), findsOneWidget);
      expect(t.widget<TextField>(box()).controller!.text, words);
    });

    testPhone('Go back with something typed asks first', (t) async {
      await open(t);
      await t.enterText(box(), words);
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Go back'));
      await t.tap(find.text('Go back'));
      await t.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
      await t.tap(find.text('Keep writing'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(box()).controller!.text, words);
    });

    testPhone('typing stops at the limit', (t) async {
      await open(t);
      await t.enterText(box(), 'a' * 2001);
      expect(t.widget<TextField>(box()).controller!.text.length, 2000);
    });

    testPhone('one moved from the old app that is over the limit keeps its '
        'end when it is changed', (t) async {
      final long = '${'a' * 2100} the end';
      final app = await open(t, about: long);
      await t.enterText(box(), 'Hi. $long');
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(patchSent(app), {'about': 'Hi. $long'});
    });

    testPhone('is not shown by a backend from before it', (t) async {
      final body = settingsWith();
      (body['settings'] as Map).remove('about');
      body.remove('about_max');
      await openSettings(
        t,
        settingsApp(
          replies: {
            ('GET', '/api/v1/coach/settings'): (_) => jsonReply(200, body),
          },
        ),
      );
      expect(find.text('24 hours before'), findsOneWidget);
      expect(find.text('About you'), findsNothing);
    });
  });

  group('asking before accepting one of several same-time requests', () {
    const off =
        'When students ask for the same time, Accept answers at once and '
        'declines the others.';
    SwitchListTile row(WidgetTester t) => t.widget<SwitchListTile>(
      find.byKey(const ValueKey('setting-confirm_same_time_accept')),
    );

    testPhone('is on, with what Accept does, and turns off', (t) async {
      final app = settingsApp(
        replies: {
          ('PATCH', '/api/v1/coach/settings'): (_) => jsonReply(
            200,
            settingsWith(
              settings: {'confirm_same_time_accept': false},
              lines: {'confirm_same_time_accept': off},
            ),
          ),
        },
      );
      await openSettings(t, app);
      expect(row(t).value, isTrue);
      expect(
        find.text(
          "When students ask for the same time, you're asked before "
          'accepting one, because the others are declined.',
        ),
        findsOneWidget,
      );
      await t.ensureVisible(
        find.byKey(const ValueKey('setting-confirm_same_time_accept')),
      );
      await t.pumpAndSettle();
      await t.tap(
        find.byKey(const ValueKey('setting-confirm_same_time_accept')),
      );
      await t.pumpAndSettle();
      expect(patchSent(app), {'confirm_same_time_accept': false});
      expect(row(t).value, isFalse);
      expect(find.text(off), findsOneWidget);
    });

    testPhone('is not shown by a backend from before it', (t) async {
      final body = settingsWith();
      (body['settings'] as Map).remove('confirm_same_time_accept');
      (body['lines'] as Map).remove('confirm_same_time_accept');
      await openSettings(
        t,
        settingsApp(
          replies: {
            ('GET', '/api/v1/coach/settings'): (_) => jsonReply(200, body),
          },
        ),
      );
      expect(find.text('Same-time requests'), findsNothing);
      expect(find.text('24 hours before'), findsOneWidget);
    });
  });

  // Slice 11, piece 10.
  testPhone('the hidden line shows only when the server sends it, and the '
      'trips box says how Find a coach uses it', (t) async {
    await openSettings(t, settingsApp());
    expect(find.byKey(const ValueKey('settings-hidden-line')), findsNothing);
    await t.tap(find.byKey(const ValueKey('rule-surcharges')));
    await t.pumpAndSettle();
    expect(
      find.text(
        'Find a coach shows students how far this is from their area. '
        'They never see the place.',
      ),
      findsOneWidget,
    );
  });

  testPhone('"Show me in Find a coach" is on, and turns off', (t) async {
    const off =
        "You're not in Find a coach. Anyone with your link can still book you.";
    final app = settingsApp(
      replies: {
        ('PATCH', '/api/v1/coach/settings'): (_) => jsonReply(
          200,
          settingsWith(
            settings: {'in_find_a_coach': false},
            lines: {'in_find_a_coach': off},
          ),
        ),
      },
    );
    await openSettings(t, app);
    final tile = find.byKey(const ValueKey('setting-in_find_a_coach'));
    await scrollTo(t, tile);
    expect(t.widget<SwitchListTile>(tile).value, isTrue);
    expect(find.bySemanticsLabel(RegExp('^Show me in Find')), findsOneWidget);
    expect(
      find.text(
        "Students who don't know you yet can find you and your open group "
        'classes.',
      ),
      findsOneWidget,
    );
    await t.tap(tile);
    await t.pumpAndSettle();
    expect(patchSent(app), {'in_find_a_coach': false});
    expect(t.widget<SwitchListTile>(tile).value, isFalse);
    expect(find.text(off), findsOneWidget);
  });

  testPhone('a server from before the Find a coach switch shows no switch', (
    t,
  ) async {
    final body = settingsWith();
    (body['settings'] as Map).remove('in_find_a_coach');
    (body['lines'] as Map).remove('in_find_a_coach');
    await openSettings(
      t,
      settingsApp(
        replies: {
          ('GET', '/api/v1/coach/settings'): (_) => jsonReply(200, body),
        },
      ),
    );
    await scrollTo(t, find.byKey(const ValueKey('tag-kid_friendly')));
    expect(find.text('Show me in Find a coach'), findsNothing);
  });

  testPhone('while hidden for points, Settings says so under the name', (
    t,
  ) async {
    const hidden =
        "You're hidden from Find a coach until you have fewer than 5 "
        'penalty points. Your students can still book you.';
    final body = settingsWith();
    (body['find_coach'] as Map<String, dynamic>)['hidden_line'] = hidden;
    await openSettings(
      t,
      settingsApp(
        replies: {
          ('GET', '/api/v1/coach/settings'): (_) => jsonReply(200, body),
        },
      ),
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('settings-hidden-line')),
        matching: find.text(hidden),
      ),
      findsOneWidget,
    );
  });

  test('a server without the Find a coach lines reads as none', () {
    final body = settingsWith()..remove('find_coach');
    final settings = CoachSettings.fromJson(body);
    expect((settings.hiddenLine, settings.tripsStartLine), (null, null));
  });

  testPhone('"Where your trips start", which Earnings and New lesson send the '
      'coach to, has its own row and opens its box', (t) async {
    await openSettings(t, settingsApp());
    final row = find.byKey(const ValueKey('rule-trips-start'));
    expect(
      find.descendant(of: row, matching: find.text('Not picked yet')),
      findsOneWidget,
    );
    await t.ensureVisible(row);
    await t.tap(row);
    await t.pumpAndSettle();
    expect(
      t.getTopLeft(find.byKey(const ValueKey('surcharge-start'))).dy,
      lessThan(t.getTopLeft(find.byKey(const ValueKey('tier-0-km'))).dy),
    );
  });

  testPhone('the row "Where your trips start" shows the place picked', (
    t,
  ) async {
    await openSettings(
      t,
      settingsApp(
        replies: {
          ('GET', '/api/v1/coach/settings'): (_) => jsonReply(
            200,
            settingsWith(
              settings: {
                'trips_start_from': 'Kallang Tennis Centre',
                'trips_start_place_id': 'place-1',
                'trips_start_address': '52 Stadium Rd, Singapore',
              },
            ),
          ),
        },
      ),
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('rule-trips-start')),
        matching: find.text('Kallang Tennis Centre'),
      ),
      findsOneWidget,
    );
  });

  testPhone('distance surcharges are saved together', (t) async {
    final app = settingsApp(
      replies: {
        ('PATCH', '/api/v1/coach/settings'): (_) =>
            jsonReply(200, settingsWith()),
      },
    );
    await openSettings(t, app);
    await t.tap(find.byKey(const ValueKey('rule-surcharges')));
    await t.pumpAndSettle();
    TextField box(String key) => t.widget<TextField>(
      find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(TextField),
      ),
    );
    expect(box('tier-0-km').controller!.text, '5');
    expect(box('tier-1-dollars').controller!.text, '40');

    await t.tap(find.text('Add a distance'));
    await t.pumpAndSettle();
    Finder field(String key) => find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byType(TextField),
    );
    // The same distance twice is refused here.
    await t.enterText(field('tier-2-km'), '10');
    await t.enterText(field('tier-2-dollars'), '60');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.text('Use a different distance for each charge.'), findsOne);
    expect(patchSent(app), isNull);

    await t.enterText(field('tier-2-km'), '15');
    await t.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('surcharge-start')),
        matching: find.byType(TextField),
      ),
      '238801',
    );
    await t.tap(find.byKey(const ValueKey('surcharge-no-trip')));
    await t.pumpAndSettle();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(patchSent(app), {
      'surcharge_tiers': [
        {'km': 5, 'dollars': 30},
        {'km': 10, 'dollars': 40},
        {'km': 15, 'dollars': 60},
      ],
      'trips_start_from': '238801',
      'surcharge_when_no_trip': true,
    });
    expect(find.text('Distance charge saved.'), findsOneWidget);
  });

  group('charging the distance when no trip happens', () {
    final tile = find.byKey(const ValueKey('surcharge-no-trip'));

    testPhone('is turned off', (t) async {
      final app = settingsApp(
        replies: {
          ('GET', '/api/v1/coach/settings'): (_) => jsonReply(
            200,
            settingsWith(settings: {'surcharge_when_no_trip': true}),
          ),
          ('PATCH', '/api/v1/coach/settings'): (_) =>
              jsonReply(200, settingsWith()),
        },
      );
      await openSettings(t, app);
      await t.tap(find.byKey(const ValueKey('rule-surcharges')));
      await t.pumpAndSettle();
      expect(t.widget<SwitchListTile>(tile).value, isTrue);
      await t.tap(tile);
      await t.pumpAndSettle();
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(patchSent(app), {'surcharge_when_no_trip': false});
    });

    testPhone('put back after a lost answer is sent, as the first press may '
        'have been saved', (t) async {
      var lost = true;
      final app = settingsApp(
        replies: {
          ('PATCH', '/api/v1/coach/settings'): (o) =>
              lost ? noAnswer(o) : jsonReply(200, settingsWith()),
        },
      );
      await openSettings(t, app);
      await t.tap(find.byKey(const ValueKey('rule-surcharges')));
      await t.pumpAndSettle();
      await t.tap(tile);
      await t.pumpAndSettle();
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(patchSent(app), {'surcharge_when_no_trip': true});

      lost = false;
      await t.tap(tile);
      await t.pumpAndSettle();
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(patchSent(app), containsPair('surcharge_when_no_trip', false));
    });
  });

  testPhone('a refusal of the distance surcharges goes once what it was about '
      'is changed', (t) async {
    await openSettings(t, settingsApp());
    await t.tap(find.byKey(const ValueKey('rule-surcharges')));
    await t.pumpAndSettle();
    Finder field(String key) => find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byType(TextField),
    );
    final refusal = find.text('Use a different distance for each charge.');
    Future<void> refused() async {
      await t.enterText(field('tier-1-km'), '5');
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(refusal, findsOneWidget);
    }

    await refused();
    // Reading on, or looking at the place, changes nothing.
    await t.showKeyboard(field('surcharge-start'));
    await t.pumpAndSettle();
    expect(refusal, findsOneWidget);

    for (final (key, text) in [
      ('tier-1-km', '10'),
      ('tier-1-dollars', '45'),
      ('surcharge-start', '238801'),
    ]) {
      await refused();
      await t.enterText(field(key), text);
      await t.pumpAndSettle();
      expect(refusal, findsNothing, reason: key);
    }

    await refused();
    await t.tap(find.byTooltip('Remove this distance').last);
    await t.pumpAndSettle();
    expect(refusal, findsNothing, reason: 'the distance taken away');
  });

  test(
    'where trips start: a picked place, a typed one, and an older answer',
    () {
      final picked = CoachSettings.fromJson(
        settingsWith(
          settings: {
            'trips_start_from': 'Kallang Tennis Centre',
            'trips_start_place_id': 'place-1',
            'trips_start_address': '52 Stadium Rd, Singapore',
          },
        ),
      );
      expect(picked.tripsStartPlaceId, 'place-1');
      expect(picked.tripsStartAddress, '52 Stadium Rd, Singapore');

      final typed = CoachSettings.fromJson(
        settingsWith(settings: {'trips_start_from': '238801'}),
      );
      expect(typed.tripsStartFrom, '238801');
      expect(typed.tripsStartPlaceId, isNull);

      final older = settingsWith();
      (older['settings'] as Map<String, dynamic>)
        ..remove('trips_start_place_id')
        ..remove('trips_start_address');
      expect(CoachSettings.fromJson(older).tripsStartPlaceId, isNull);
    },
  );

  testPhone('where your trips start is searched and picked', (t) async {
    final app = settingsApp(
      replies: {
        ('POST', '/api/v1/places/search'): (_) =>
            jsonReply(200, readExample('places')),
        ('POST', '/api/v1/places'): (_) => jsonReply(200, {
          'place': {
            'id': 'place-1',
            'address': 'Kallang Tennis Centre, 52 Stadium Rd, Singapore',
          },
        }),
        ('PATCH', '/api/v1/coach/settings'): (_) =>
            jsonReply(200, settingsWith()),
      },
    );
    await openSettings(t, app);
    await t.tap(find.byKey(const ValueKey('rule-surcharges')));
    await t.pumpAndSettle();
    final start = find.descendant(
      of: find.byKey(const ValueKey('surcharge-start')),
      matching: find.byType(TextField),
    );
    // Not a lesson's place: one box, with no court line, and the coach's
    // last lesson places are not offered.
    expect(start, findsOneWidget);
    await t.tap(start);
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', '/api/v1/places'), isEmpty);
    expect(app.requestsTo('POST', '/api/v1/places/search'), isEmpty);

    await t.enterText(start, 'kall');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('POST', '/api/v1/places/search').single.data,
      containsPair('q', 'kall'),
    );
    expect(find.text('Pick the place'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('place-suggestion-0')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('place-picked')), findsOneWidget);

    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    // Not the distances: another phone may have changed them since.
    expect(patchSent(app), {
      'trips_start_from': 'Kallang Tennis Centre',
      'trips_start_place_id': 'place-1',
    });
    expect(find.text('Distance charge saved.'), findsOneWidget);
  });

  testPhone('another place of the same name is sent as the new start', (
    t,
  ) async {
    final app = settingsApp(
      replies: {
        ('GET', '/api/v1/coach/settings'): (_) => jsonReply(
          200,
          settingsWith(
            settings: {
              'trips_start_from': 'Kallang Tennis Centre',
              'trips_start_place_id': 'place-old',
            },
          ),
        ),
        ('POST', '/api/v1/places/search'): (_) =>
            jsonReply(200, readExample('places')),
        ('POST', '/api/v1/places'): (_) => jsonReply(200, {
          'place': {
            'id': 'place-1',
            'address': 'Kallang Tennis Centre, 52 Stadium Rd, Singapore',
          },
        }),
        ('PATCH', '/api/v1/coach/settings'): (_) =>
            jsonReply(200, settingsWith()),
      },
    );
    await openSettings(t, app);
    await t.tap(find.byKey(const ValueKey('rule-surcharges')));
    await t.pumpAndSettle();
    await t.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('surcharge-start')),
        matching: find.byType(TextField),
      ),
      'kall',
    );
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('place-suggestion-0')));
    await t.pumpAndSettle();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(patchSent(app), {
      'trips_start_from': 'Kallang Tennis Centre',
      'trips_start_place_id': 'place-1',
    });
  });

  testPhone('a picked start shows its address, and other words lose the '
      'place', (t) async {
    final app = settingsApp(
      replies: {
        ('GET', '/api/v1/coach/settings'): (_) => jsonReply(
          200,
          settingsWith(
            settings: {
              'trips_start_from': 'Kallang Tennis Centre',
              'trips_start_place_id': 'place-1',
              'trips_start_address': '52 Stadium Rd, Singapore',
            },
          ),
        ),
        ('PATCH', '/api/v1/coach/settings'): (o) =>
            (o.data as Map)['trips_start_from'] == 'My home'
            ? errorReply(422, 'place_pick')
            : jsonReply(200, settingsWith()),
      },
    );
    await openSettings(t, app);
    await t.tap(find.byKey(const ValueKey('rule-surcharges')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('place-picked')), findsOneWidget);
    expect(find.text('52 Stadium Rd, Singapore'), findsOneWidget);

    // Other words are no longer that place; the server's refusal shows.
    final start = find.descendant(
      of: find.byKey(const ValueKey('surcharge-start')),
      matching: find.byType(TextField),
    );
    await t.enterText(start, 'My home');
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('place-picked')), findsNothing);
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(patchSent(app)!.containsKey('trips_start_place_id'), isFalse);
    expect(patchSent(app)!['trips_start_from'], 'My home');
    expect(find.text('test message for place_pick'), findsOneWidget);

    // The words that were picked are that place again.
    await t.enterText(start, 'Kallang Tennis Centre');
    await t.pumpAndSettle();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(patchSent(app), isEmpty, reason: 'as it was, so nothing changed');
    expect(find.text('Distance charge saved.'), findsOneWidget);
  });

  testPhone('a set-up step opened from Settings has no step count or Skip', (
    t,
  ) async {
    final app = settingsApp();
    await openSettings(t, app);
    await t.tap(find.text('Weekly hours'));
    await t.pumpAndSettle();
    expect(find.textContaining('of 6'), findsNothing);
    expect(find.text('Skip'), findsNothing);
    expect(find.text('Save'), findsOneWidget);
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.text('Your profile and settings'), findsOneWidget);
  });

  testPhone('settings that fail to load can be tried again', (t) async {
    var fail = true;
    final app = settingsApp(
      replies: {
        ('GET', '/api/v1/coach/settings'): (_) => fail
            ? errorReply(500, 'server_error')
            : jsonReply(200, settingsWith()),
      },
    );
    await openSettings(t, app);
    expect(find.text("Couldn't load your settings."), findsOneWidget);
    fail = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('24 hours before'), findsOneWidget);
  });

  testPhone('Sign out signs out', (t) async {
    final app = settingsApp();
    await openSettings(t, app);
    await scrollTo(t, find.byKey(const ValueKey('settings-sign-out')));
    await t.tap(find.byKey(const ValueKey('settings-sign-out')));
    await t.pumpAndSettle();
    expect(app.requestsTo('DELETE', '/api/v1/session'), hasLength(1));
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  group('Sign out on all phones', () {
    const path = '/api/v1/sessions';
    const label = 'Sign out on all phones';
    const notice = 'You are signed out on every phone and in every browser.';

    Future<void> ask(WidgetTester t, TestApp app) async {
      await openSettings(t, app);
      await scrollTo(t, find.text(label));
      await t.tap(find.text(label));
      await t.pumpAndSettle();
      expect(find.text('Sign out on all phones?'), findsOneWidget);
    }

    testPhone('asks first, and then the sign-in screen says it is done', (
      t,
    ) async {
      final app = settingsApp(
        replies: {
          ('DELETE', path): (_) => jsonReply(200, {'notice': notice}),
        },
      );
      await ask(t, app);
      expect(app.requestsTo('DELETE', path), isEmpty);
      await t.tap(find.byKey(const ValueKey('calendar-sheet-confirm')));
      await t.pumpAndSettle();
      expect(app.requestsTo('DELETE', path), hasLength(1));
      expect(await app.tokens.read(), isNull);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text(notice), findsOneWidget);
    });

    testPhone('"Stay signed in" changes nothing', (t) async {
      final app = settingsApp();
      await ask(t, app);
      await t.tap(find.text('Stay signed in'));
      await t.pumpAndSettle();
      expect(app.requestsTo('DELETE', path), isEmpty);
      expect(find.text(label), findsOneWidget);
    });

    testPhone('pressed again while it is on its way, it asks nothing', (
      t,
    ) async {
      final app = settingsApp(
        replies: {
          ('DELETE', path): (_) => jsonReply(200, {'notice': notice}),
        },
      );
      await ask(t, app);
      final answer = slow(app);
      await t.tap(find.byKey(const ValueKey('calendar-sheet-confirm')));
      await t.pumpAndSettle();
      await t.tap(find.text('Signing out…'));
      await t.pumpAndSettle();
      expect(find.text('Sign out on all phones?'), findsNothing);
      answer();
      await t.pumpAndSettle();
      expect(app.requestsTo('DELETE', path), hasLength(1));
      expect(find.text('Continue with Google'), findsOneWidget);
    });

    testPhone('when it fails it says so, and nobody is signed out', (t) async {
      final app = settingsApp(
        replies: {('DELETE', path): (_) => errorReply(500, 'server_error')},
      );
      await ask(t, app);
      await t.tap(find.byKey(const ValueKey('calendar-sheet-confirm')));
      await t.pumpAndSettle();
      expect(find.text('test message for server_error'), findsOneWidget);
      expect(await app.tokens.read(), 'tok');
      expect(find.text(label), findsOneWidget);
    });
  });

  testWidgets('on a computer the side menu opens it too', (t) async {
    t.view.physicalSize = const Size(1280, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = settingsApp();
    await app.pump(t);
    await t.tap(find.byKey(const ValueKey('side-menu-settings')));
    await t.pumpAndSettle();
    expect(find.text('Your profile and settings'), findsOneWidget);
    expect(app.container.read(routerProvider).state.uri.path, Routes.settings);

    // The menu still says where the coach is on a row's own screen.
    await t.ensureVisible(find.text('Reviews'));
    await t.pumpAndSettle();
    await t.tap(find.text('Reviews'));
    await t.pumpAndSettle();
    expect(
      app.container.read(routerProvider).state.uri.path,
      Routes.settingsReviews,
    );
    expect(
      t.widget<HcSideMenu>(find.byType(HcSideMenu)).settingsSelected,
      isTrue,
    );
  });
}
