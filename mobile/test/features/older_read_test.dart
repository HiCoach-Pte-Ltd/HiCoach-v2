import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_api.dart';
import '../support/older_read.dart';
import '../support/parse_example.dart' show readExample;
import 'lesson/student_no_show_test.dart' as no_show;
import 'links/group_class_test.dart' as links;
import 'links/links_test.dart' as links show open, tapText;
import 'packages/packages_test.dart' as packages;
import 'payments/wallet_test.dart' as wallet;
import 'schedule/requests_view_test.dart' as requests;
import 'schedule/schedule_support.dart';
import 'settings/settings_screen_test.dart' as settings;
import 'setup/setup_screens_test.dart' as setup;
import 'students/student_screen_test.dart' as students;

/// A coach opens the app again on a slow signal, so every screen is read
/// again, and changes something before those answers are there. The older
/// answer must not undo the change on the screen. (Notifications and the
/// calendar have theirs beside their own tests.)
void main() {
  testPhone('an accepted request does not come back', (t) async {
    final accepted = {requests.james, requests.priya};
    final after = example('coach_requests');
    (after['requests'] as List).removeWhere(
      (r) => accepted.contains((r as Map)['id']),
    );
    final schedule = example('coach_schedule');
    final app = scheduleApp(
      schedule: schedule,
      answerReply: (_) {
        schedule['requests_waiting'] = 2;
        return requests.answered(accepted, declinedNames: ['Priya Lim']);
      },
    );
    // Home brings its own count, as the server has it by now.
    final reply = app.adapter.reply;
    app.adapter.reply = (o) => o.path == '/api/v1/coach/home'
        ? jsonReply(
            200,
            example('coach_home')
              ..['requests_waiting'] = schedule['requests_waiting'],
          )
        : reply(o);
    await requests.openRequests(t, app);
    await olderReadLands(
      t,
      app,
      path: '/api/v1/coach/requests',
      after: after,
      press: () async {
        await t.tap(find.widgetWithText(OutlinedButton, 'Accept').first);
        await requests.confirmAccept(t);
      },
      shows: () {
        expect(find.text('James Wu'), findsNothing);
        expect(find.bySemanticsLabel('Requests, 2'), findsOneWidget);
      },
    );
  });

  testPhone('money withdrawn is not offered again', (t) async {
    final app = wallet.walletApp(
      replies: {
        ('POST', '/api/v1/coach/withdrawals'): (_) =>
            jsonReply(201, wallet.withdrawnWallet()),
      },
    );
    await wallet.openWallet(t, app);
    await olderReadLands(
      t,
      app,
      path: '/api/v1/coach/wallet',
      after: wallet.withdrawnWallet(),
      press: () async {
        await t.tap(find.byKey(const ValueKey('wallet-withdraw')));
        await t.pumpAndSettle();
        await t.tap(find.widgetWithText(TextButton, 'Withdraw'));
      },
      shows: () {
        expect(
          find.text(r'S$1,399.56 is to be paid on Sun 13 Dec.'),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(FilledButton, r'Withdraw S$1,399.56'),
          findsNothing,
        );
      },
    );
  });

  testPhone('a no-show recorded stays recorded', (t) async {
    final app = await no_show.open(t);
    final after = example('coach_lesson');
    no_show.started(after, recorded: true);
    await olderReadLands(
      t,
      app,
      path: no_show.lessonPath,
      after: after,
      press: () => t.tap(no_show.record),
      shows: () => expect(no_show.undo, findsOneWidget),
    );
  });

  testPhone('a class shown in Find a coach stays shown', (t) async {
    Map<String, dynamic> listed(bool on) {
      final j = links.classExample();
      (j['group_class'] as Map<String, dynamic>)['listed'] = on;
      return j;
    }

    final app = links.classApp(
      details: listed(false),
      reply: (o) => o.method == 'PATCH' ? jsonReply(200, listed(true)) : null,
    );
    await links.open(t, app, Routes.groupClass(links.classId));
    await olderReadLands(
      t,
      app,
      path: '${links.classesPath}/${links.classId}',
      after: listed(true),
      press: () => links.tapText(t, 'Anyone'),
      shows: () => expect(
        find.textContaining('Nobody sees who is in it.'),
        findsOneWidget,
      ),
    );
  });

  testPhone('a setting switched off stays off', (t) async {
    final off = settings.settingsWith(settings: {'custom_times': false});
    final app = settings.settingsApp(
      replies: {
        ('PATCH', '/api/v1/coach/settings'): (_) => jsonReply(200, off),
      },
    );
    await settings.openSettings(t, app);
    final tile = find.byKey(const ValueKey('rule-custom-times'));
    await t.scrollUntilVisible(tile, 200);
    await olderReadLands(
      t,
      app,
      path: '/api/v1/coach/settings',
      after: off,
      press: () => t.tap(tile),
      shows: () => expect(t.widget<SwitchListTile>(tile).value, isFalse),
    );
  });

  testPhone('a package deleted stays deleted', (t) async {
    final app = packages.packagesApp();
    await packages.openSaved(t, app);
    await olderReadLands(
      t,
      app,
      path: '/api/v1/coach/packages',
      after: packages.packagesWith({'packages': <Object?>[]}),
      press: () async {
        await packages.tapText(t, 'Delete this package');
        await t.tap(find.text('Delete').last);
      },
      shows: () => expect(find.text('No packages yet'), findsOneWidget),
    );
  });

  testPhone('a date back on the usual hours stays so', (t) async {
    final usual = {
      ...readExample('coach_weekly_hours')! as Map<String, dynamic>,
      'other_dates': <Object?>[],
    };
    final app = setup.setupApp(
      replies: {
        ('DELETE', '/api/v1/coach/weekly_hours/other_dates/2027-02-01'): (_) =>
            jsonReply(200, usual),
      },
    );
    await setup.open(t, app, Routes.setupHours);
    final button = find.text('Use usual hours');
    await t.scrollUntilVisible(
      button,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await olderReadLands(
      t,
      app,
      path: '/api/v1/coach/weekly_hours',
      after: usual,
      press: () => t.tap(button),
      shows: () => expect(button, findsNothing),
    );
  });

  testPhone('a note saved stays', (t) async {
    final app = await students.openChloe(t);
    const note = {'text': 'Serve is better', 'saved_on': 'Sat 12 Dec'};
    await t.enterText(find.byType(TextField), 'Serve is better');
    await t.pump();
    await olderReadLands(
      t,
      app,
      path: students.chloePage,
      after: {...students.pageJson(), 'note': note},
      press: () => t.tap(find.widgetWithText(FilledButton, 'Save')),
      shows: () {
        expect(find.text('Serve is better'), findsOneWidget);
        expect(find.textContaining('Sat 12 Dec'), findsWidgets);
      },
    );
  });
}
