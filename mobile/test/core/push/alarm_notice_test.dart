import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/push/firebase_push_phone.dart';
import 'package:hi_coach/core/push/push_phone.dart';

// The alarm when the app is closed (slice 8, piece 8). On Android the
// server sends an alarm data-only (Push::Fcm); the background handler turns
// it into the app's own notice, which is what is checked here, without the
// plugin or Firebase.

/// A coach's booking request, as Push::Fcm sends it to an Android phone.
Map<String, dynamic> _alarm({String channel = 'requests'}) => {
  'kind': 'booking_requested',
  'address': '/schedule?show=requests',
  'alarm': 'true',
  'channel': channel,
  'user': 'u1',
  'title': 'Booking request',
  'body': 'Marcus Tan asked for a lesson on Sat 19 Dec, 9:00 am.',
};

void main() {
  test('an alarm becomes a full-screen notice in Requests and alarms, with '
      'no category and the notification sound', () {
    final notice = localNoticeFor(_alarm(), shownByPhone: false)!;
    expect(notice.title, 'Booking request');
    expect(
      notice.body,
      'Marcus Tan asked for a lesson on Sat 19 Dec, 9:00 am.',
    );
    expect(notice.channel, 'requests');
    expect(notice.fullScreen, isTrue);

    final android = androidDetailsFor(notice);
    expect(android.channelId, 'hicoach_requests');
    expect(android.channelName, 'Requests and alarms');
    expect(android.fullScreenIntent, isTrue);
    // No category: "alarm", "reminder" and "event" go through Do Not
    // Disturb's exceptions, and the alarm never overrides the phone's sound
    // settings.
    expect(android.category, isNull);
    expect(android.importance, Importance.high);
    expect(android.priority, Priority.high);
    // The phone's notification sound, never the alarm sound or the alarm
    // stream, so silent mode silences it.
    expect(android.playSound, isTrue);
    expect(android.sound, isNull);
    expect(android.audioAttributesUsage, AudioAttributesUsage.notification);
  });

  test('the daily briefing goes in Reminders, still full-screen; a channel '
      'the app has no channel for falls back to Requests and alarms', () {
    final briefing = localNoticeFor(
      _alarm(channel: 'reminders'),
      shownByPhone: false,
    )!;
    expect([briefing.channel, briefing.fullScreen], ['reminders', true]);
    expect(androidDetailsFor(briefing).channelName, 'Reminders');

    final unknown = localNoticeFor(
      _alarm(channel: 'later'),
      shownByPhone: false,
    )!;
    expect(unknown.channel, 'requests');
  });

  test('a push the phone shows itself (it came with a notification), or one '
      'with nothing to show or open, gets no notice of the app', () {
    expect(localNoticeFor(_alarm(), shownByPhone: true), isNull);
    expect(
      localNoticeFor({..._alarm()}..remove('title'), shownByPhone: false),
      isNull,
    );
    expect(
      localNoticeFor({..._alarm()}..remove('address'), shownByPhone: false),
      isNull,
    );
  });

  test('a data-only push that is no alarm shows as an ordinary notice', () {
    final notice = localNoticeFor({
      ..._alarm(channel: 'other'),
      'alarm': 'false',
    }, shownByPhone: false)!;
    expect([notice.channel, notice.fullScreen], ['other', false]);
    final android = androidDetailsFor(notice);
    expect(android.fullScreenIntent, isFalse);
    expect(android.category, isNull);
  });

  test(
    'a full-screen notice that fails falls back to a plain one in the same '
    'channel, with the same id; a fallback that fails too ends quietly',
    () async {
      final notice = localNoticeFor(_alarm(), shownByPhone: false)!;
      final tried = <(int, AndroidNotificationDetails)>[];
      await showLocalNotice(
        notice,
        messageId: '0:1702450000%abc',
        show: (id, details) async {
          tried.add((id, details));
          if (details.fullScreenIntent) throw StateError('no full screen');
        },
      );
      expect(tried, hasLength(2));
      expect(tried.first.$2.fullScreenIntent, isTrue);
      expect(tried.last.$2.fullScreenIntent, isFalse);
      expect(tried.last.$2.channelId, 'hicoach_requests');
      expect(tried.last.$1, tried.first.$1);

      var calls = 0;
      await showLocalNotice(
        notice,
        messageId: null,
        show: (_, _) async {
          calls++;
          throw StateError('no notices at all');
        },
      );
      expect(calls, 2);
    },
  );

  test("a notice's id comes from Firebase's message id, so a message handed "
      'over twice shows once; without one, from the clock', () {
    final now = DateTime.utc(2026, 12, 13, 1);
    final id = localNoticeId('0:1702450000%abc', now);
    expect(localNoticeId('0:1702450000%abc', now.add(Duration.zero)), id);
    expect(localNoticeId('0:1702450000%abc', DateTime.utc(2027)), id);
    expect(localNoticeId('0:1702450000%abd', now), isNot(id));
    for (final i in [id, localNoticeId('x' * 300, now)]) {
      expect(i, inInclusiveRange(0, (1 << 31) - 1));
    }
    expect(
      localNoticeId(null, now),
      now.millisecondsSinceEpoch.remainder(1 << 31),
    );
    expect(localNoticeId('', now), localNoticeId(null, now));
  });

  test('the same notice of the list sent twice, as two Firebase messages, '
      'shows once, and its tap says which it is', () async {
    final notice = localNoticeFor({
      ..._alarm(),
      'notice': 'n1',
    }, shownByPhone: false)!;
    final shown = <int>{};
    for (final message in ['0:1%a', '0:2%b']) {
      await showLocalNotice(
        notice,
        messageId: message,
        show: (id, _) async => shown.add(id),
      );
    }
    expect(shown, hasLength(1));
    expect(noticeFromPayload(jsonEncode(notice.data))!.id, 'n1');
  });

  test('tapping the notice, or its opening the app, opens what the push '
      'names, for its login; nothing of the words is kept', () {
    final notice = localNoticeFor(_alarm(), shownByPhone: false)!;
    final payload = jsonEncode(notice.data);
    expect(payload, isNot(contains('Marcus')));

    final opened = noticeFromPayload(payload)!;
    expect(opened.kind, 'booking_requested');
    expect(opened.address, '/schedule?show=requests');
    expect(opened.alarm, isTrue);
    expect(opened.channel, 'requests');
    expect(opened.login, 'u1');

    expect(opened.body, isNull);

    expect(noticeFromPayload(null), isNull);
    expect(noticeFromPayload('not json'), isNull);
  });

  test("the daily briefing's words survive its own notice, for the screen "
      'to show while offline', () {
    const line = 'Tomorrow: 2 lessons, the first at 7:30 am';
    final briefingData = {
      'kind': 'briefing',
      'address': '/briefing?date=2026-12-14',
      'alarm': 'true',
      'channel': 'reminders',
      'user': 'u1',
      'title': 'Daily briefing',
      'body': line,
    };
    final notice = localNoticeFor(briefingData, shownByPhone: false)!;
    final opened = noticeFromPayload(jsonEncode(notice.data))!;
    expect(opened.body, line);
    expect(opened.address, '/briefing?date=2026-12-14');
  });
}
