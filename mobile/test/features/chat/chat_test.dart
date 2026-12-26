import 'dart:async';
import 'dart:ui' show AppLifecycleState, Size;

import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey, SystemChannels;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/providers.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/core/widgets/empty_state_card.dart';
import 'package:hi_coach/core/widgets/ink_band.dart';
import 'package:hi_coach/features/chat/chat_controller.dart'
    show chatPeopleProvider;
import 'package:hi_coach/features/chat/chat_models.dart';
import 'package:material_ui/material_ui.dart'
    show Focus, ListView, OutlinedButton, RichText, TextField, ValueKey;

import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/widgets/typed_text.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart';
import '../../support/slow_sheet.dart';
import '../../support/student_screens.dart' show spoken;
import '../links/links_test.dart'
    show FakeSharing, checkJson, field, tapText, typeIn;
import '../../support/find_words.dart';

/// Sat 12 Dec 2026, 8:45 am Singapore time, as an instant.
final _saturdayMorning = DateTime.utc(2026, 12, 12, 0, 45);

/// Lisa's chat in the examples.
const _lisa = '5f0c1a52-7d0e-4c0b-9a51-0d4b7f2c1a01';
const _chats = '/api/v1/coach/conversations';

/// Lisa herself, and the lesson on the card in the cards example.
const _lisaPerson = '0b9d2c4e-6a1f-4e3b-8d27-3c5e7f9a1b06';
const _cardLesson = 'c3f1a7d2-5b8e-4a90-9e14-7d2b6c8f0a21';

Map<String, dynamic> _example(String name) =>
    readExample(name)! as Map<String, dynamic>;

/// The chat example with its fields changed.
Map<String, dynamic> _thread({
  String? earlier,
  bool whatsapp = true,
  String? blocked,
  List<Object?>? messages,
}) {
  final json = _example('coach_conversation');
  json['earlier'] = earlier;
  if (!whatsapp) (json['conversation'] as Map)['whatsapp_url'] = null;
  (json['conversation'] as Map)['blocked'] = blocked;
  if (messages != null) json['messages'] = messages;
  return json;
}

Map<String, dynamic> _message(String id, String text, {bool mine = true}) => {
  'id': id,
  'text': text,
  'sent_by': mine ? 'coach' : 'student',
  'mine': mine,
  'from': null,
  'sent_at': '2026-12-12T08:45:00+08:00',
  'time': '8:45 am',
  'day': 'Today',
  'seen': false,
  'card': null,
};

/// The messages of the cards example: Lisa's text, the lesson card, then the
/// booking page card.
List<Map<String, dynamic>> _cardMessages() => [
  for (final m in _example('coach_conversation_cards')['messages'] as List)
    m as Map<String, dynamic>,
];

/// A signed-in coach on Home: the examples answer, and any of [replies] (by
/// method and path) answers instead.
TestApp chatApp({
  Map<(String, String), FutureOr<ResponseBody> Function(RequestOptions)>
      replies =
      const {},
  List<Override> overrides = const [],
}) => TestApp(
  token: 'tok',
  now: _saturdayMorning,
  overrides: overrides,
  reply: (o) {
    final own = replies[(o.method, o.path)];
    if (own != null) return own(o);
    return switch ((o.method, o.path)) {
      (_, '/api/v1/me') => jsonReply(200, {'user': userJson()}),
      ('GET', '/api/v1/coach/home') => jsonReply(200, _example('coach_home')),
      ('GET', '/api/v1/coach/requests') => jsonReply(200, {
        'requests': <Object?>[],
      }),
      ('GET', _chats) => jsonReply(200, _example('coach_conversations')),
      ('GET', '$_chats/$_lisa') => jsonReply(200, _thread()),
      ('POST', '$_chats/$_lisa/read') => jsonReply(200, {'unread': 1}),
      _ => errorReply(404, 'not_found'),
    };
  },
);

void testPhone(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await body(t);
  });
}

final _box = find.byKey(const ValueKey('chat-text'));

String _typed(WidgetTester t) => t.widget<TextField>(_box).controller!.text;

/// From Home to the Messages tab.
Future<void> openMessages(WidgetTester t, TestApp app) async {
  await app.pump(t);
  await t.tap(find.text('Messages'));
  await t.pumpAndSettle();
}

/// From Home to Lisa's chat.
Future<void> openLisa(WidgetTester t, TestApp app) async {
  await openMessages(t, app);
  await t.tap(find.byKey(const ValueKey('chat-$_lisa')));
  await t.pumpAndSettle();
}

void main() {
  test('the examples parse', () {
    final list = ChatList.fromJson(_example('coach_conversations'));
    expect(list.chats.map((c) => c.name), [
      'Lisa Moh',
      'Marcus Tan',
      'Priya Lim',
    ]);
    expect(list.chats.map((c) => c.unread), [1, 2, 0]);
    expect(list.unread, 3);
    expect(list.nextPage, isNull);
    expect(list.chats[0].preview, 'Great, see you at 11.');
    expect(list.chats[1].preview, startsWith('HiCoach: Hi both'));
    expect(list.chats[2].preview, startsWith('You: Hi Priya'));

    final thread = ChatThread.fromJson(_example('coach_conversation'));
    expect(thread.name, 'Lisa Moh');
    expect(thread.whatsappUrl, 'https://wa.me/6591230006');
    expect(thread.messages.map((m) => m.sender), [
      ChatSender.student,
      ChatSender.coach,
      ChatSender.student,
      ChatSender.staff,
    ]);
    expect(thread.messages.map((m) => m.seen), [false, true, false, false]);
    expect(thread.messages.last.from, 'HiCoach');
    expect(thread.earlier, isNull);
    expect(thread.personId, _lisaPerson);
    expect(thread.firstName, 'Lisa');
    expect(thread.blocked, isNull);
    expect(thread.messages.every((m) => m.card == null), isTrue);

    final cards = ChatThread.fromJson(_example('coach_conversation_cards'));
    final lesson = cards.messages[1].card!;
    expect(lesson.lesson, isTrue);
    expect(lesson.title, "Chloe's serve");
    expect(lesson.lines, [
      'Wed 16 Dec, 8:00 am',
      'Condo court, East Coast',
      r'S$80',
    ]);
    expect(lesson.status, 'open');
    expect(lesson.statusLine, 'Waiting for Lisa to accept');
    expect(lesson.lessonId, _cardLesson);
    final page = cards.messages[2].card!;
    expect(page.lesson, isFalse);
    expect(page.lessonId, isNull);
    expect(page.url, 'https://hicoach.app/daniel-reyes');

    expect(
      ChatThread.fromJson(_thread(blocked: 'by_you')).blocked,
      ChatBlock.byYou,
    );
    expect(
      ChatThread.fromJson(_thread(blocked: 'by_them')).blocked,
      ChatBlock.byThem,
    );
    expect(
      () => ChatThread.fromJson(_thread(blocked: 'by_staff')),
      throwsFormatException,
    );
  });

  testPhone('the Messages tab lists the chats with their unread counts', (
    t,
  ) async {
    final app = chatApp();
    await openMessages(t, app);
    for (final s in [
      'Lisa Moh',
      'Parent of Chloe',
      'Great, see you at 11.',
      '8:30 am',
      'Marcus Tan',
      'Yesterday',
      'Priya Lim',
      "You: Hi Priya, bring the new racket on Monday and we'll try it.",
      'Wed',
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    // Each chat's own count sits on its row.
    Finder count(String id, String n) => find.descendant(
      of: find.byKey(ValueKey('chat-$id')),
      matching: find.text(n),
    );
    expect(count(_lisa, '1'), findsOneWidget);
    expect(count('5f0c1a52-7d0e-4c0b-9a51-0d4b7f2c1a02', '2'), findsOneWidget);
    // The tab's number is the total the list carries.
    expect(find.bySemanticsLabel('Messages, 3 unread'), findsOneWidget);
    expect(app.container.read(unreadMessagesProvider), 3);
  });

  // The app in a browser gets no push for a message: the number comes with the
  // requests, which are asked for once a minute anyway.
  testPhone('a new message changes the Messages number within a minute, on '
      'another screen and with the list open', (t) async {
    var unread = 1;
    final app = TestApp(
      token: 'tok',
      now: _saturdayMorning,
      alarm: true,
      reply: (o) => switch ((o.method, o.path)) {
        (_, '/api/v1/me') => jsonReply(200, {'user': userJson()}),
        ('GET', '/api/v1/coach/home') => jsonReply(200, {
          ..._example('coach_home'),
          'unread_messages': unread,
        }),
        ('GET', '/api/v1/coach/requests') => jsonReply(200, {
          'requests': <Object?>[],
          'news_mark': 'one',
          'unread_messages': unread,
        }),
        ('GET', _chats) => jsonReply(200, {
          ..._example('coach_conversations'),
          'unread': unread,
        }),
        _ => errorReply(404, 'not_found'),
      },
    );
    Future<void> aMinute() async {
      await t.pump(const Duration(minutes: 1));
      await t.pumpAndSettle();
    }

    await app.pump(t);
    expect(find.bySemanticsLabel('Messages, 1 unread'), findsOneWidget);
    unread = 2;
    final before = app.adapter.requests.length;
    await aMinute();
    expect(find.bySemanticsLabel('Messages, 2 unread'), findsOneWidget);
    expect(
      app.adapter.requests.skip(before).map((r) => r.path),
      everyElement('/api/v1/coach/requests'),
      reason: 'nothing more is asked for',
    );

    // The list itself follows, and is read once for it.
    await t.tap(find.text('Messages'));
    await t.pumpAndSettle();
    final lists = app.requestsTo('GET', _chats).length;
    await aMinute();
    expect(app.requestsTo('GET', _chats), hasLength(lists));
    unread = 3;
    await aMinute();
    await aMinute();
    expect(find.bySemanticsLabel('Messages, 3 unread'), findsOneWidget);
    expect(app.requestsTo('GET', _chats), hasLength(lists + 1));
  });

  testPhone('with no chats it says so, and offers New message', (t) async {
    final app = chatApp(
      replies: {
        ('GET', _chats): (_) => jsonReply(200, {
          'conversations': <Object?>[],
          'next_page': null,
          'unread': 0,
        }),
        ('GET', '$_chats/people'): (_) =>
            jsonReply(200, {'people': <Object?>[]}),
      },
    );
    await openMessages(t, app);
    expect(find.text('No messages yet'), findsOneWidget);
    await t.tap(find.text('New message').last);
    await t.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(HcEmptyStateCard),
        matching: find.textContaining(
          'lesson, a lesson link or a package with you',
        ),
      ),
      findsOneWidget,
    );
  });

  testPhone('chats that fail to load can be tried again', (t) async {
    var fail = true;
    final app = chatApp(
      replies: {
        ('GET', _chats): (_) => fail
            ? errorReply(500, 'server_error')
            : jsonReply(200, _example('coach_conversations')),
      },
    );
    await openMessages(t, app);
    expect(find.text("Couldn't load your messages."), findsOneWidget);
    fail = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('Lisa Moh'), findsOneWidget);
  });

  testPhone('more chats load a page at a time', (t) async {
    final first = _example('coach_conversations')..['next_page'] = 2;
    final second = {
      'conversations': [
        {
          'id': 'c-old',
          'name': 'Alex Tan',
          'line': null,
          'unread': 0,
          'last_message': {
            'text': 'Thanks coach',
            'sent_by': 'student',
            'when': '5 Dec',
          },
        },
      ],
      'next_page': null,
      'unread': 3,
    };
    final app = chatApp(
      replies: {
        ('GET', _chats): (o) =>
            jsonReply(200, o.queryParameters['page'] == '2' ? second : first),
      },
    );
    await openMessages(t, app);
    expect(find.text('Alex Tan'), findsNothing);
    await t.tap(find.text('Show more'));
    await t.pumpAndSettle();
    expect(find.text('Alex Tan'), findsOneWidget);
    expect(find.text('Lisa Moh'), findsOneWidget);
    expect(find.text('Show more'), findsNothing);
  });

  testPhone('a chat shows its messages by day, HiCoach by name, and Seen', (
    t,
  ) async {
    // Once the chat is read, the API counts one unread message, not three.
    var read = false;
    final app = chatApp(
      replies: {
        ('GET', _chats): (_) => jsonReply(
          200,
          _example('coach_conversations')..['unread'] = read ? 1 : 3,
        ),
        ('POST', '$_chats/$_lisa/read'): (_) {
          read = true;
          return jsonReply(200, {'unread': 1});
        },
      },
    );
    await openLisa(t, app);
    for (final s in [
      'Lisa Moh',
      'Parent of Chloe',
      'Yesterday',
      'Today',
      "Hi Daniel, is Saturday's lesson still on if it rains in the morning?",
      "Hi Lisa, yes. If the court is wet I'll message you by 10.",
      '6:05 pm',
      '6:20 pm · Seen',
      'Great, see you at 11.',
      'HiCoach',
      "Hi both, HiCoach here. Lisa's package was topped up.",
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    // Opening it tells the API it was read, and the tab's number follows.
    expect(app.requestsTo('POST', '$_chats/$_lisa/read'), hasLength(1));
    expect(app.container.read(unreadMessagesProvider), 1);
    // Back on Messages.
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.text('Marcus Tan'), findsOneWidget);
    expect(find.bySemanticsLabel('Messages, 1 unread'), findsOneWidget);
  });

  testPhone('sending a message adds it and moves Seen off the older one', (
    t,
  ) async {
    final app = chatApp(
      replies: {
        ('POST', '$_chats/$_lisa/messages'): (_) =>
            jsonReply(201, {'message': _message('m-new', 'On my way.')}),
      },
    );
    await openLisa(t, app);
    // Nothing typed: Send does nothing.
    await t.tap(find.byKey(const ValueKey('chat-send')));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '$_chats/$_lisa/messages'), isEmpty);

    await t.enterText(find.byKey(const ValueKey('chat-text')), ' On my way. ');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('chat-send')));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '$_chats/$_lisa/messages').single.data, {
      'text': 'On my way.',
    });
    expect(find.text('On my way.'), findsOneWidget);
    expect(find.words('8:45 am'), findsOneWidget);
    expect(find.words('6:20 pm · Seen'), findsNothing);
    expect(find.words('6:20 pm'), findsOneWidget);
    expect(
      t
          .widget<TextField>(find.byKey(const ValueKey('chat-text')))
          .controller!
          .text,
      isEmpty,
    );
    // Theirs is said to have gone, not read back.
    expect(t.takeAnnouncements().map((a) => a.message), ['Sent']);
  });

  testPhone("a message on its way isn't back in the box, to be sent twice", (
    t,
  ) async {
    final app = chatApp(
      replies: {
        ('POST', '$_chats/$_lisa/messages'): (_) =>
            jsonReply(201, {'message': _message('m-new', 'On my way.')}),
      },
    );
    await openLisa(t, app);
    await t.enterText(_box, 'On my way.');
    await t.pumpAndSettle();
    final gate = Completer<void>();
    app.adapter.hold = gate.future;
    await t.tap(find.byKey(const ValueKey('chat-send')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(app.requestsTo('POST', '$_chats/$_lisa/messages'), hasLength(1));
    // The rest answers; the message is still on its way.
    app.adapter.hold = null;
    await goTo(t, app, Routes.messages);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('chat-$_lisa')));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(_box).controller!.text, isEmpty);
    gate.complete();
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '$_chats/$_lisa/messages'), hasLength(1));
  });

  testPhone('Messages shows the message just sent', (t) async {
    var sent = false;
    final app = chatApp(
      replies: {
        ('GET', _chats): (_) {
          final list = _example('coach_conversations');
          final last = (list['conversations'] as List).first as Map;
          if (sent) (last['last_message'] as Map)['text'] = 'On my way.';
          return jsonReply(200, list);
        },
        ('POST', '$_chats/$_lisa/messages'): (_) {
          sent = true;
          return jsonReply(201, {'message': _message('m-new', 'On my way.')});
        },
      },
    );
    await openLisa(t, app);
    await t.enterText(_box, 'On my way.');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('chat-send')));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(_box, findsNothing);
    expect(find.textContaining('On my way.'), findsOneWidget);
  });

  testPhone('a chat read from a notice on Home takes its messages off the '
      'number', (t) async {
    final app = chatApp(
      replies: {
        ('GET', '/api/v1/coach/home'): (_) =>
            jsonReply(200, _example('coach_home')..['unread_messages'] = 3),
      },
    );
    await app.pump(t);
    expect(find.bySemanticsLabel('Messages, 3 unread'), findsOneWidget);
    app.container.read(routerProvider).push(Routes.chat(_lisa));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('Messages, 1 unread'), findsOneWidget);
  });

  // First week in the browser, 24 Dec 2026: Back lost a message half typed.
  testPhone('a message half typed is there when the coach comes back', (
    t,
  ) async {
    final app = chatApp();
    await openLisa(t, app);
    final box = find.byKey(const ValueKey('chat-text'));
    expect(TypedText.asksBeforeRefresh, isFalse);
    await t.enterText(box, 'Shall we');
    // A browser asks before a refresh loses it, on another page too.
    expect(TypedText.asksBeforeRefresh, isTrue);
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(box, findsNothing);
    expect(TypedText.asksBeforeRefresh, isTrue);
    await t.tap(find.byKey(const ValueKey('chat-$_lisa')));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(box).controller!.text, 'Shall we');
    expect(app.requestsTo('POST', '$_chats/$_lisa/messages'), isEmpty);
    await t.enterText(box, '');
    expect(TypedText.asksBeforeRefresh, isFalse);
    // Nor is anything left to lose once the coach has signed out.
    await t.enterText(box, 'Shall we');
    app.container.read(sessionControllerProvider.notifier).signOut().ignore();
    await t.pumpAndSettle();
    expect(box, findsNothing);
    expect(TypedText.asksBeforeRefresh, isFalse);
  });

  testPhone('a message the API refuses stays in the box with the reason', (
    t,
  ) async {
    final app = chatApp(
      replies: {
        ('POST', '$_chats/$_lisa/messages'): (_) =>
            errorReply(422, 'invalid_message'),
      },
    );
    await openLisa(t, app);
    await t.enterText(find.byKey(const ValueKey('chat-text')), 'Hello');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('chat-send')));
    await t.pumpAndSettle();
    expect(find.text('test message for invalid_message'), findsOneWidget);
    expect(
      t
          .widget<TextField>(find.byKey(const ValueKey('chat-text')))
          .controller!
          .text,
      'Hello',
    );
  });

  testPhone('what is typed while a message is on its way stays in the box', (
    t,
  ) async {
    final app = chatApp(
      replies: {
        ('POST', '$_chats/$_lisa/messages'): (_) =>
            jsonReply(201, {'message': _message('m-new', 'On my way.')}),
      },
    );
    await openLisa(t, app);
    await t.enterText(_box, 'On my way.');
    await t.pump();
    final answer = slow(app);
    await t.tap(find.byKey(const ValueKey('chat-send')));
    await t.pump();
    await t.enterText(_box, 'On my way. Bring water');
    answer();
    await t.pumpAndSettle();
    expect(find.text('On my way.'), findsOneWidget);
    expect(_typed(t), 'Bring water');
  });

  testPhone('a message that got there though its answer was lost leaves the '
      'box', (t) async {
    var taken = false;
    final app = chatApp(
      replies: {
        ('GET', '$_chats/$_lisa'): (_) {
          final json = _thread();
          if (taken) {
            (json['messages'] as List).add(_message('m-new', 'On my way.'));
          }
          return jsonReply(200, json);
        },
        ('POST', '$_chats/$_lisa/messages'): (_) =>
            errorReply(500, 'server_error'),
      },
    );
    await openLisa(t, app);
    await t.enterText(_box, 'On my way.');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('chat-send')));
    await t.pumpAndSettle();
    // Not known yet: it stays, to send again.
    app.live.signal(_lisa);
    await t.pumpAndSettle();
    expect(_typed(t), 'On my way.');
    expect(find.text('test message for server_error'), findsOneWidget);

    taken = true;
    app.live.signal(_lisa);
    await t.pumpAndSettle();
    expect(find.text('On my way.'), findsOneWidget);
    expect(_typed(t), isEmpty);
    expect(find.text('test message for server_error'), findsNothing);
  });

  testPhone('earlier messages load above the ones shown', (t) async {
    final app = chatApp(
      replies: {
        ('GET', '$_chats/$_lisa'): (o) => jsonReply(
          200,
          o.queryParameters['before'] == 'm-first'
              ? _thread(
                  messages: [
                    _message('m-old', 'See you next week.')
                      ..['day'] = 'Sat 5 Dec',
                  ],
                )
              : _thread(earlier: 'm-first'),
        ),
      },
    );
    await openLisa(t, app);
    expect(find.text('See you next week.'), findsNothing);
    await t.tap(find.text('Earlier messages'));
    await t.pumpAndSettle();
    expect(find.text('See you next week.'), findsOneWidget);
    expect(find.text('Sat 5 Dec'), findsOneWidget);
    expect(find.text('Great, see you at 11.'), findsOneWidget);
    expect(find.text('Earlier messages'), findsNothing);
  });

  testPhone('someone reading further up stays there when a message comes', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 800);
    final messages = [
      for (var i = 1; i <= 40; i++) _message('m$i', 'Message $i', mine: false),
    ];
    final app = chatApp(
      replies: {
        ('GET', '$_chats/$_lisa'): (_) =>
            jsonReply(200, _thread(messages: [...messages])),
      },
    );
    await openLisa(t, app);
    double top(int i) => t.getTopLeft(find.text('Message $i')).dy;

    // At the end: the newest message comes into view.
    messages.add(_message('m41', 'Message 41', mine: false));
    app.live.signal(_lisa);
    await t.pumpAndSettle();
    final end = top(41);

    // With words selected at the end, which then scroll out of sight.
    await t.longPress(find.text('Message 40'));
    await t.pumpAndSettle();
    await t.drag(find.text('Message 38'), const Offset(0, 500));
    await t.pumpAndSettle();
    final before = top(30);
    messages.add(
      _message('m42', 'A longer one. ' * 12, mine: false)..['day'] = 'Later',
    );
    app.live.signal(_lisa);
    await t.pumpAndSettle();
    expect(top(30), before);

    // Their own message brings them to the end.
    messages.add(_message('m43', 'Message 43'));
    app.live.signal(_lisa);
    await t.pumpAndSettle();
    // Their own has no border, which is 1 px.
    expect(top(43), closeTo(end, 1));
  });

  testPhone("a message's words can be copied", (t) async {
    final copied = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await openLisa(t, chatApp());
    await t.longPress(find.text('Great, see you at 11.'));
    await t.pumpAndSettle();
    await t.tap(find.text('Copy'));
    await t.pumpAndSettle();
    expect(copied, hasLength(1));
    expect('Great, see you at 11.', contains(copied.single));
  });

  group('a link in a message', () {
    const site = 'https://example.com/Court?id=2';
    const own = 'https://hicoach.app/daniel-reyes';
    Map<String, dynamic> linked(String url) => {
      ..._message('m-link', 'See $url, court 2.', mine: false),
      'parts': [
        {'text': 'See ', 'link': false},
        {'text': url, 'link': true},
        {'text': ', court 2.', 'link': false},
      ],
    };

    Future<FakeSharing> openWith(WidgetTester t, String url) async {
      final sharing = FakeSharing();
      final app = chatApp(
        overrides: [sharingProvider.overrideWithValue(sharing)],
        replies: {
          ('GET', '$_chats/$_lisa'): (_) =>
              jsonReply(200, _thread(messages: [linked(url)])),
        },
      );
      await openLisa(t, app);
      return sharing;
    }

    testPhone('to another site opens only after its address was read', (
      t,
    ) async {
      final sharing = await openWith(t, site);
      await t.tap(find.text(site));
      await t.pumpAndSettle();
      expect(find.text('Open this link?'), findsOneWidget);
      expect(find.text(site), findsNWidgets(2));
      await t.tap(find.text('Not now'));
      await t.pumpAndSettle();
      expect(sharing.opened, isEmpty);

      await t.tap(find.text(site));
      await t.pumpAndSettle();
      await t.tap(find.text('Open link'));
      await t.pumpAndSettle();
      expect(sharing.opened, [Uri.parse(site)]);
    });

    testPhone('to hicoach.app opens at once', (t) async {
      final sharing = await openWith(t, own);
      await t.tap(find.text(own));
      await t.pumpAndSettle();
      expect(find.text('Open this link?'), findsNothing);
      expect(sharing.opened, [Uri.parse(own)]);
    });

    testPhone('is a link to a screen reader, and Tab and Enter reach it', (
      t,
    ) async {
      final semantics = t.ensureSemantics();
      await openWith(t, site);
      expect(
        t.getSemantics(find.text(site)),
        isSemantics(label: site, isLink: true, hasTapAction: true),
      );
      expect(find.bySemanticsLabel(RegExp('Lisa: See')), findsOneWidget);
      final link = Focus.of(t.element(find.text(site)));
      for (var i = 0; i < 12 && !link.hasPrimaryFocus; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
      }
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.text('Open this link?'), findsOneWidget);
      semantics.dispose();
    });
  });

  testPhone('photos and videos go to the other person on WhatsApp', (t) async {
    final sharing = FakeSharing();
    final app = chatApp(
      overrides: [sharingProvider.overrideWithValue(sharing)],
    );
    await openLisa(t, app);
    await t.tap(find.byKey(const ValueKey('chat-add')));
    await t.pumpAndSettle();
    expect(find.text('Send to Lisa'), findsOneWidget);
    expect(find.text('A photo or video on WhatsApp'), findsOneWidget);
    expect(
      find.text("Opens Lisa's WhatsApp chat: chat here is for messages"),
      findsOneWidget,
    );
    await t.tap(find.byKey(const ValueKey('add-whatsapp')));
    await t.pumpAndSettle();
    expect(sharing.opened, [Uri.parse('https://wa.me/6591230006')]);
    expect(find.text('Send to Lisa'), findsNothing);
  });

  testPhone("WhatsApp that won't open says so", (t) async {
    final app = chatApp(
      overrides: [sharingProvider.overrideWithValue(FakeSharing(opens: false))],
    );
    await openLisa(t, app);
    await t.tap(find.byKey(const ValueKey('chat-add')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('add-whatsapp')));
    await t.pumpAndSettle();
    expect(find.text("WhatsApp couldn't be opened."), findsOneWidget);
  });

  testPhone('someone without a WhatsApp number has no WhatsApp to open', (
    t,
  ) async {
    final sharing = FakeSharing();
    final app = chatApp(
      overrides: [sharingProvider.overrideWithValue(sharing)],
      replies: {
        ('GET', '$_chats/$_lisa'): (_) =>
            jsonReply(200, _thread(whatsapp: false)),
      },
    );
    await openLisa(t, app);
    await t.tap(find.byKey(const ValueKey('chat-add')));
    await t.pumpAndSettle();
    expect(
      find.text("Lisa hasn't added a WhatsApp number yet"),
      findsOneWidget,
    );
    // The row does nothing.
    await t.tap(find.byKey(const ValueKey('add-whatsapp')));
    await t.pumpAndSettle();
    expect(sharing.opened, isEmpty);
    expect(find.text('Send to Lisa'), findsOneWidget);
  });

  testPhone('cards show what they carry, and a lesson card opens its lesson', (
    t,
  ) async {
    final app = chatApp(
      replies: {
        ('GET', '$_chats/$_lisa'): (_) =>
            jsonReply(200, _example('coach_conversation_cards')),
        ('GET', '/api/v1/coach/lessons/$_cardLesson'): (_) =>
            jsonReply(200, _example('coach_lesson')),
      },
    );
    await openLisa(t, app);
    for (final s in [
      'Can Chloe do Wednesday morning instead?',
      "Chloe's serve",
      'Wed 16 Dec, 8:00 am',
      'Condo court, East Coast',
      r'S$80',
      'Waiting for Lisa to accept',
      'Book a lesson with Daniel',
      'hicoach.app/daniel-reyes',
    ]) {
      expect(find.words(s), findsOneWidget, reason: s);
    }
    // The line the chat list shows for a card isn't drawn in the chat.
    expect(find.words('Lesson: Wed 16 Dec, 8:00 am'), findsNothing);
    expect(find.text('Booking page'), findsNothing);

    await t.tap(find.byKey(const ValueKey('chat-card-$_cardLesson')));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('GET', '/api/v1/coach/lessons/$_cardLesson'),
      isNotEmpty,
    );
    expect(find.text('Book a lesson with Daniel'), findsNothing);
  });

  testPhone('the booking page goes into the chat as a card', (t) async {
    final app = chatApp(
      replies: {
        ('POST', '$_chats/$_lisa/messages'): (_) =>
            jsonReply(201, {'message': _cardMessages()[2]}),
      },
    );
    await openLisa(t, app);
    await t.tap(find.byKey(const ValueKey('chat-add')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('add-booking-page')));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '$_chats/$_lisa/messages').single.data, {
      'card': 'booking_page',
    });
    expect(find.text('Book a lesson with Daniel'), findsOneWidget);
    expect(find.text('hicoach.app/daniel-reyes'), findsOneWidget);
    expect(find.text('Send to Lisa'), findsNothing);
  });

  testPhone('while the booking page is on its way it can\'t be sent again', (
    t,
  ) async {
    final answer = Completer<ResponseBody>();
    final app = chatApp(
      replies: {('POST', '$_chats/$_lisa/messages'): (_) => answer.future},
    );
    await openLisa(t, app);
    final add = find.byKey(const ValueKey('chat-add'));
    await t.tap(add);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('add-booking-page')));
    await t.pumpAndSettle();
    await t.tap(add);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('add-booking-page')), findsNothing);

    answer.complete(errorReply(409, 'chat_blocked'));
    await t.pumpAndSettle();
    await t.tap(add);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('add-booking-page')), findsOneWidget);
    expect(app.requestsTo('POST', '$_chats/$_lisa/messages'), hasLength(1));
  });

  testPhone('a card the API refuses shows the reason above the box', (t) async {
    final app = chatApp(
      replies: {
        ('POST', '$_chats/$_lisa/messages'): (_) =>
            errorReply(409, 'chat_blocked'),
      },
    );
    await openLisa(t, app);
    await t.tap(find.byKey(const ValueKey('chat-add')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('add-booking-page')));
    await t.pumpAndSettle();
    expect(find.text('test message for chat_blocked'), findsOneWidget);
  });

  testPhone(
    'a lesson is sent from the chat as a card, for who Lisa books for',
    (t) async {
      final app = chatApp(
        replies: {
          ('GET', '/api/v1/coach/students'): (_) => jsonReply(200, {
            'students': [
              {
                'learner_id': 'l-chloe',
                'payer_id': _lisaPerson,
                'name': 'Lisa Moh',
                'learner_name': 'Chloe',
                'line': 'Parent of Chloe',
                'for_child': true,
              },
              {
                'learner_id': 'l-marcus',
                'payer_id': 'p-marcus',
                'name': 'Marcus Tan',
                'learner_name': 'Marcus Tan',
                'line': null,
                'for_child': false,
              },
            ],
          }),
          ('GET', '/api/v1/coach/lesson_links/check'): (_) =>
              jsonReply(200, checkJson()),
          ('POST', '$_chats/$_lisa/lesson_card'): (_) =>
              jsonReply(201, {'message': _cardMessages()[1]}),
        },
      );
      await openLisa(t, app);
      await t.tap(find.byKey(const ValueKey('chat-add')));
      await t.pumpAndSettle();
      expect(find.text('Lisa accepts it from the chat'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('add-lesson')));
      await t.pumpAndSettle();

      expect(find.text('Send a lesson in the chat'), findsOneWidget);
      // No group class, no search, and only who Lisa books for.
      expect(find.text('Group class'), findsNothing);
      expect(find.text('Search your students'), findsNothing);
      expect(find.text('Marcus Tan'), findsNothing);
      expect(
        app.requestsTo('GET', '/api/v1/coach/students').single.queryParameters,
        {'payer_id': _lisaPerson, 'for_lesson': 'true'},
      );
      // Lisa books for Chloe only, so Chloe is picked already.
      expect(find.text('Chloe'), findsOneWidget);
      expect(find.text('Change'), findsOneWidget);
      expect(find.text('Someone new'), findsNothing);

      // "Change" shows the list again, and the pick can be made by hand.
      await tapText(t, 'Change');
      expect(find.text('Change'), findsNothing);
      expect(find.text('Someone new'), findsOneWidget);
      expect(find.text('They add the name when they accept.'), findsOneWidget);
      await tapText(t, 'Chloe');
      expect(find.text('Change'), findsOneWidget);
      await typeIn(t, 'Place', 'Condo court, East Coast');
      await tapText(t, 'Send in chat');

      final sent =
          app.requestsTo('POST', '$_chats/$_lisa/lesson_card').single.data
              as Map<String, dynamic>;
      expect(sent['student'], {
        'learner_id': 'l-chloe',
        'payer_id': _lisaPerson,
      });
      expect(sent['location_name'], 'Condo court, East Coast');
      expect(sent['starts_at'], '2026-12-13T09:00:00+08:00');
      // No lesson link is made the other way.
      expect(app.requestsTo('POST', '/api/v1/coach/lesson_links'), isEmpty);

      // Back in the chat, with the card at the end.
      expect(find.text('Send a lesson in the chat'), findsNothing);
      expect(find.text("Chloe's serve"), findsOneWidget);
      expect(find.text('Waiting for Lisa to accept'), findsOneWidget);
      expect(find.text('Great, see you at 11.'), findsOneWidget);
    },
  );

  testPhone('a lesson the API refuses stays on the form with the reason', (
    t,
  ) async {
    final app = chatApp(
      replies: {
        ('GET', '/api/v1/coach/students'): (_) =>
            jsonReply(200, {'students': <Object?>[]}),
        ('GET', '/api/v1/coach/lesson_links/check'): (_) =>
            jsonReply(200, checkJson()),
        ('POST', '$_chats/$_lisa/lesson_card'): (_) =>
            errorReply(422, 'link_student'),
      },
    );
    await openLisa(t, app);
    await t.tap(find.byKey(const ValueKey('chat-add')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('add-lesson')));
    await t.pumpAndSettle();
    // Lisa books for nobody yet, so "Someone new" is picked already.
    expect(find.text('Someone new'), findsOneWidget);
    expect(find.text('Change'), findsOneWidget);
    expect(find.text('For a child'), findsOneWidget);
    await typeIn(t, 'Place', 'Condo court');
    await tapText(t, 'Send in chat');
    expect(
      (app.requestsTo('POST', '$_chats/$_lisa/lesson_card').single.data
          as Map<String, dynamic>)['student'],
      {'new': true, 'for_child': false},
    );
    expect(find.text('test message for link_student'), findsOneWidget);
    expect(find.text('Send a lesson in the chat'), findsOneWidget);
  });

  testPhone('nobody is picked when the person books for several students', (
    t,
  ) async {
    final app = chatApp(
      replies: {
        ('GET', '/api/v1/coach/students'): (_) => jsonReply(200, {
          'students': [
            {
              'learner_id': 'l-chloe',
              'payer_id': _lisaPerson,
              'name': 'Lisa Moh',
              'learner_name': 'Chloe',
              'line': 'Parent of Chloe',
              'for_child': true,
            },
            {
              'learner_id': 'l-ethan',
              'payer_id': _lisaPerson,
              'name': 'Lisa Moh',
              'learner_name': 'Ethan',
              'line': 'Parent of Ethan',
              'for_child': true,
            },
          ],
        }),
        ('GET', '/api/v1/coach/lesson_links/check'): (_) =>
            jsonReply(200, checkJson()),
      },
    );
    await openLisa(t, app);
    await t.tap(find.byKey(const ValueKey('chat-add')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('add-lesson')));
    await t.pumpAndSettle();
    // The coach chooses between the two children; neither is guessed.
    expect(find.text('Chloe'), findsOneWidget);
    expect(find.text('Ethan'), findsOneWidget);
    expect(find.text('Someone new'), findsOneWidget);
    expect(find.text('Change'), findsNothing);
    await tapText(t, 'Ethan');
    expect(find.text('Change'), findsOneWidget);
    expect(find.text('Chloe'), findsNothing);
  });

  testPhone('Report this chat sends what happened to HiCoach', (t) async {
    var refuse = true;
    final app = chatApp(
      replies: {
        ('POST', '$_chats/$_lisa/report'): (_) => refuse
            ? errorReply(422, 'invalid_report')
            : jsonReply(201, {'reported': true}),
      },
    );
    await openLisa(t, app);
    await t.tap(find.byKey(const ValueKey('chat-menu')));
    await t.pumpAndSettle();
    expect(find.text('Chat with Lisa'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('menu-report')));
    await t.pumpAndSettle();
    expect(find.text('Chat with Lisa'), findsNothing);

    // Nothing written: nothing is sent.
    await t.tap(find.text('Send to HiCoach'));
    await t.pumpAndSettle();
    expect(find.text('Say what happened.'), findsOneWidget);
    expect(app.requestsTo('POST', '$_chats/$_lisa/report'), isEmpty);

    // What the API refuses shows in the sheet, which stays open.
    await t.enterText(
      field('What happened?'),
      ' Rude messages late at night. ',
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Send to HiCoach'));
    await t.pumpAndSettle();
    expect(find.text('test message for invalid_report'), findsOneWidget);

    refuse = false;
    await t.tap(find.text('Send to HiCoach'));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '$_chats/$_lisa/report').last.data, {
      'reason': 'Rude messages late at night.',
    });
    expect(find.text('Send to HiCoach'), findsNothing);
    expect(
      find.text("Sent to HiCoach. We'll look at this chat."),
      findsOneWidget,
    );
  });

  testPhone('while a report is on its way it can\'t be sent again', (t) async {
    final answer = Completer<ResponseBody>();
    final app = chatApp(
      replies: {('POST', '$_chats/$_lisa/report'): (_) => answer.future},
    );
    await openLisa(t, app);
    await t.tap(find.byKey(const ValueKey('chat-menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('menu-report')));
    await t.pumpAndSettle();
    await t.enterText(field('What happened?'), 'Rude messages.');
    await t.tap(find.text('Send to HiCoach'));
    await t.pump();
    await t.tap(find.text('Sending…'));
    await t.pump();
    answer.complete(jsonReply(201, {'reported': true}));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '$_chats/$_lisa/report'), hasLength(1));
  });

  testPhone('a report whose sheet was closed early is still answered', (
    t,
  ) async {
    var refuse = true;
    final app = chatApp(
      replies: {
        ('POST', '$_chats/$_lisa/report'): (_) => refuse
            ? errorReply(422, 'invalid_report')
            : jsonReply(201, {'reported': true}),
      },
    );
    await openLisa(t, app);
    Future<void> report() async {
      await t.tap(find.byKey(const ValueKey('chat-menu')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('menu-report')));
      await t.pumpAndSettle();
      await t.enterText(field('What happened?'), 'Rude messages.');
      await t.pumpAndSettle();
      await closeSheetBeforeAnswer(t, app, find.text('Send to HiCoach'));
      // The chat is still there.
      expect(find.byKey(const ValueKey('chat-menu')), findsOneWidget);
    }

    await report();
    expect(find.text('test message for invalid_report'), findsOneWidget);
    refuse = false;
    await report();
    expect(
      find.text("Sent to HiCoach. We'll look at this chat."),
      findsOneWidget,
    );
  });

  testPhone('Block stops the chat until the coach unblocks', (t) async {
    final app = chatApp(
      replies: {
        ('POST', '$_chats/$_lisa/block'): (_) =>
            jsonReply(200, _thread(blocked: 'by_you')),
        ('DELETE', '$_chats/$_lisa/block'): (_) => jsonReply(200, _thread()),
      },
    );
    await openLisa(t, app);
    await t.tap(find.byKey(const ValueKey('chat-menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('menu-block')));
    await t.pumpAndSettle();
    expect(find.text('Block Lisa?'), findsOneWidget);
    await expectLater(t, meetsGuideline(textContrastGuideline));

    // "Go back" blocks nobody.
    await t.tap(find.text('Go back'));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '$_chats/$_lisa/block'), isEmpty);
    expect(find.byKey(const ValueKey('chat-text')), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('chat-menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('menu-block')));
    await t.pumpAndSettle();
    await t.tap(find.text('Block Lisa'));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '$_chats/$_lisa/block'), hasLength(1));
    expect(
      find.text('You blocked Lisa. Neither of you can send messages here.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('chat-text')), findsNothing);
    expect(find.byKey(const ValueKey('chat-add')), findsNothing);
    // The messages stay.
    expect(find.text('Great, see you at 11.'), findsOneWidget);

    // The menu now offers Unblock.
    await t.tap(find.byKey(const ValueKey('chat-menu')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('menu-block')), findsNothing);
    await t.tap(find.byKey(const ValueKey('menu-unblock')));
    await t.pumpAndSettle();
    expect(app.requestsTo('DELETE', '$_chats/$_lisa/block'), hasLength(1));
    expect(find.byKey(const ValueKey('chat-text')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-unblock')), findsNothing);
  });

  testPhone('Unblock under a blocked chat brings the box back', (t) async {
    var blocked = true;
    final app = chatApp(
      replies: {
        ('GET', '$_chats/$_lisa'): (_) =>
            jsonReply(200, _thread(blocked: blocked ? 'by_you' : null)),
        ('DELETE', '$_chats/$_lisa/block'): (_) {
          blocked = false;
          return jsonReply(200, _thread());
        },
      },
    );
    await openLisa(t, app);
    expect(find.byKey(const ValueKey('chat-text')), findsNothing);
    await t.tap(find.byKey(const ValueKey('chat-unblock')));
    await t.pumpAndSettle();
    expect(app.requestsTo('DELETE', '$_chats/$_lisa/block'), hasLength(1));
    expect(find.byKey(const ValueKey('chat-text')), findsOneWidget);
  });

  // On its side the phone has no room for what stands under a blocked chat, so
  // that goes to the end of the messages, and back when it is turned again.
  testPhone('turning the phone keeps the place and the selected words', (
    t,
  ) async {
    const up = Size(390, 700);
    t.view.physicalSize = up;
    final app = chatApp(
      replies: {
        ('GET', '$_chats/$_lisa'): (_) => jsonReply(
          200,
          _thread(
            blocked: 'by_you',
            messages: [for (var i = 1; i <= 40; i++) _message('m$i', 'Hi $i')],
          ),
        ),
      },
    );
    await openLisa(t, app);
    final words = find.text('Hi 38');
    await t.longPress(words);
    await t.pumpAndSettle();
    bool selected() => t
        .renderObject<RenderParagraph>(
          find.descendant(of: words, matching: find.byType(RichText)),
        )
        .selections
        .isNotEmpty;
    expect(selected(), isTrue);
    final unblock = find.byKey(const ValueKey('chat-unblock'));
    bool inList() => find
        .ancestor(of: unblock, matching: find.byType(ListView))
        .evaluate()
        .isNotEmpty;
    expect(inList(), isFalse);
    final newest = t.getRect(find.text('Hi 40'));

    t.view.physicalSize = const Size(700, 190);
    await t.pumpAndSettle();
    expect(inList(), isTrue);
    t.view.physicalSize = up;
    await t.pumpAndSettle();
    expect(inList(), isFalse);
    expect(t.getRect(find.text('Hi 40')), newest);
    expect(selected(), isTrue);
  });

  testPhone('a chat the other person blocked says so, with nothing to undo', (
    t,
  ) async {
    final app = chatApp(
      replies: {
        ('GET', '$_chats/$_lisa'): (_) =>
            jsonReply(200, _thread(blocked: 'by_them')),
      },
    );
    await openLisa(t, app);
    expect(find.text("You can't send messages in this chat."), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-text')), findsNothing);
    expect(find.byKey(const ValueKey('chat-unblock')), findsNothing);
    // The coach can still block from their side, or report.
    await t.tap(find.byKey(const ValueKey('chat-menu')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('menu-report')), findsOneWidget);
    expect(find.byKey(const ValueKey('menu-block')), findsOneWidget);
  });

  testPhone('a chat with a person who closed their account can be read, '
      "says so in the API's words, and offers nobody to block", (t) async {
    const line =
        'Lisa is no longer on HiCoach. You can still read this chat, but no '
        'new messages can be sent.';
    final closed = _thread(blocked: 'by_them', whatsapp: false);
    (closed['conversation'] as Map)
      ..['blocked_line'] = line
      ..['can_block'] = false;
    final app = chatApp(
      replies: {('GET', '$_chats/$_lisa'): (_) => jsonReply(200, closed)},
    );
    await openLisa(t, app);
    expect(find.text(line), findsOneWidget);
    expect(find.text('Great, see you at 11.'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-text')), findsNothing);
    expect(find.byKey(const ValueKey('chat-unblock')), findsNothing);
    await t.tap(find.byKey(const ValueKey('chat-menu')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('menu-report')), findsOneWidget);
    expect(find.byKey(const ValueKey('menu-block')), findsNothing);
  });

  testPhone('an empty chat nobody can write in asks for no hello', (t) async {
    final empty = _thread(blocked: 'by_them')
      ..['messages'] = <Object>[]
      ..['earlier'] = null;
    final app = chatApp(
      replies: {('GET', '$_chats/$_lisa'): (_) => jsonReply(200, empty)},
    );
    await openLisa(t, app);
    expect(find.text('No messages yet.'), findsOneWidget);
    expect(find.textContaining('Say hello'), findsNothing);
  });

  testPhone('New message with no students offers the ways to get one', (
    t,
  ) async {
    final app = chatApp(
      replies: {
        ('GET', '$_chats/people'): (_) => jsonReply(200, {'people': []}),
      },
    );
    await openMessages(t, app);
    await t.tap(find.byKey(const ValueKey('messages-new')));
    await t.pumpAndSettle();
    expect(find.textContaining('once they have a lesson'), findsOneWidget);
    expect(find.text('New lesson'), findsOneWidget);
    await t.tap(find.text('Invite students'));
    await t.pumpAndSettle();
    expect(find.text('Your booking page'), findsWidgets);
  });

  testPhone('New message that could not load has Try again', (t) async {
    var down = true;
    final app = chatApp(
      replies: {
        ('GET', '$_chats/people'): (_) => down
            ? errorReply(500, 'server_error')
            : jsonReply(200, {
                'people': [
                  {
                    'id': 'p-alex',
                    'name': 'Alex Tan',
                    'line': null,
                    'conversation_id': null,
                  },
                ],
              }),
      },
    );
    await openMessages(t, app);
    await t.tap(find.byKey(const ValueKey('messages-new')));
    await t.pumpAndSettle();
    expect(find.text("Couldn't load your students."), findsOneWidget);
    down = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text("Couldn't load your students."), findsNothing);
    expect(find.text('Alex Tan'), findsOneWidget);
  });

  testPhone('New message finds a person and opens their chat', (t) async {
    final alex = {
      'id': 'p-alex',
      'name': 'Alex Tan',
      'line': null,
      'conversation_id': null,
    };
    final lisa = {
      'id': 'p-lisa',
      'name': 'Lisa Moh',
      'line': 'Parent of Chloe',
      'conversation_id': _lisa,
    };
    final newChat = {
      'conversation': {
        'id': 'c-alex',
        'name': 'Alex Tan',
        'line': null,
        'person_id': 'p-alex',
        'whatsapp_url': null,
        'blocked': null,
        'blocked_line': null,
        'can_block': true,
        'unread': 0,
      },
      'messages': <Object?>[],
      'earlier': null,
    };
    final app = chatApp(
      replies: {
        ('GET', '$_chats/people'): (_) => jsonReply(200, {
          'people': [alex, lisa],
        }),
        ('POST', '$_chats/people'): (_) => jsonReply(200, {
          'people': [lisa],
        }),
        ('POST', _chats): (_) => jsonReply(201, newChat),
        ('GET', '$_chats/c-alex'): (_) => jsonReply(200, newChat),
      },
    );
    await openMessages(t, app);
    // On the tab's dark top, with the title.
    expect(
      find.descendant(
        of: find.byType(HcInkBand),
        matching: find.byKey(const ValueKey('messages-new')),
      ),
      findsOneWidget,
    );
    await t.tap(find.byKey(const ValueKey('messages-new')));
    await t.pumpAndSettle();
    expect(find.text('Alex Tan'), findsOneWidget);
    expect(find.text('Parent of Chloe'), findsOneWidget);

    // Found by a child's name, which stays out of the address.
    // One question once typing pauses, not one for each letter.
    for (final typed in ['c', 'ch', 'chl', 'chl ']) {
      await t.enterText(find.byType(TextField), typed);
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(app.requestsTo('POST', '$_chats/people'), isEmpty);
    await t.pump(const Duration(milliseconds: 300));
    await t.pumpAndSettle();
    final asked = app.requestsTo('POST', '$_chats/people').single;
    expect(asked.data, {'query': 'chl'});
    expect(asked.queryParameters, isEmpty);
    expect(find.text('Alex Tan'), findsNothing);
    expect(find.text('Lisa Moh'), findsOneWidget);
    await t.enterText(find.byType(TextField), '');
    await t.pump(const Duration(milliseconds: 300));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const ValueKey('person-p-alex')));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', _chats).single.data, {'person_id': 'p-alex'});
    expect(find.text('No messages yet. Say hello to Alex.'), findsOneWidget);
    // Back goes to Messages, not to the list of people.
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.text('Marcus Tan'), findsOneWidget);
  });

  testPhone("a chat that can't be opened says why", (t) async {
    final app = chatApp(
      replies: {
        ('GET', '$_chats/people'): (_) => jsonReply(200, {
          'people': [
            {
              'id': 'p-alex',
              'name': 'Alex Tan',
              'line': null,
              'conversation_id': null,
            },
          ],
        }),
        ('POST', _chats): (_) => errorReply(404, 'chat_person'),
      },
    );
    await openMessages(t, app);
    await t.tap(find.byKey(const ValueKey('messages-new')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('person-p-alex')));
    await t.pumpAndSettle();
    expect(find.text('test message for chat_person'), findsOneWidget);
  });

  testPhone('someone the coach already has a chat with opens that chat', (
    t,
  ) async {
    final app = chatApp(
      replies: {
        ('GET', '$_chats/people'): (_) => jsonReply(200, {
          'people': [
            {
              'id': 'p-lisa',
              'name': 'Lisa Moh',
              'line': 'Parent of Chloe',
              'conversation_id': _lisa,
            },
          ],
        }),
      },
    );
    await openMessages(t, app);
    await t.tap(find.byKey(const ValueKey('messages-new')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('person-p-lisa')));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', _chats), isEmpty);
    expect(find.text('Great, see you at 11.'), findsOneWidget);
  });

  testPhone('two people with one name are told apart, and a list cut short '
      'says so', (t) async {
    Map<String, Object?> wei(String id, String line) => {
      'id': id,
      'name': 'Tan Wei Ming',
      'line': line,
      'conversation_id': null,
    };
    var more = true;
    final app = chatApp(
      replies: {
        ('GET', '$_chats/people'): (_) => jsonReply(200, {
          'people': [
            wei('p-1', 'Last lesson Tue 8 Dec'),
            wei('p-2', 'No lessons yet'),
          ],
          'more': more,
        }),
      },
    );
    await openMessages(t, app);
    await t.tap(find.byKey(const ValueKey('messages-new')));
    await t.pumpAndSettle();
    expect(find.text('Last lesson Tue 8 Dec'), findsOneWidget);
    expect(find.text('No lessons yet'), findsOneWidget);
    const rest = 'Showing 2 people. Search by name to find the rest.';
    expect(find.text(rest), findsOneWidget);

    more = false;
    app.container.invalidate(chatPeopleProvider(''));
    await t.pumpAndSettle();
    expect(find.text(rest), findsNothing);
  });

  // Issue 255: a person found by typing opened nothing when tapped.
  testPhone('a person found by typing opens their chat when tapped', (t) async {
    final app = chatApp(
      replies: {
        for (final method in ['GET', 'POST'])
          (method, '$_chats/people'): (_) => jsonReply(200, {
            'people': [
              {
                'id': 'p-lisa',
                'name': 'Lisa Moh',
                'line': 'Parent of Chloe',
                'conversation_id': _lisa,
              },
            ],
          }),
      },
    );
    await openMessages(t, app);
    await t.tap(find.byKey(const ValueKey('messages-new')));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'lisa');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('person-p-lisa')));
    await t.pumpAndSettle();
    expect(find.text('Great, see you at 11.'), findsOneWidget);
  });

  testPhone("Home's answer sets the tab's number, and so does coming back", (
    t,
  ) async {
    final home = _example('coach_home')..['unread_messages'] = 2;
    final app = chatApp(
      replies: {
        ('GET', '/api/v1/coach/home'): (_) => jsonReply(200, home),
        ('GET', '$_chats/unread'): (_) => jsonReply(200, {'unread': 5}),
      },
    );
    await app.pump(t);
    expect(find.bySemanticsLabel('Messages, 2 unread'), findsOneWidget);
    // The app comes back to the front.
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', '$_chats/unread'), hasLength(1));
    expect(find.bySemanticsLabel('Messages, 5 unread'), findsOneWidget);
  });

  group('a message whose answer is lost', () {
    late List<Object?> messages;
    late bool reads;
    setUp(() {
      messages = [_message('m1', 'Morning')];
      reads = true;
    });

    /// The server keeps [made] once [keeps] says so, and never answers.
    TestApp silent(Map<String, dynamic> made, bool Function() keeps) => chatApp(
      replies: {
        ('GET', '$_chats/$_lisa'): (o) =>
            reads ? jsonReply(200, _thread(messages: messages)) : offline(o),
        ('POST', '$_chats/$_lisa/messages'): (o) {
          if (keeps()) messages = [...messages, made];
          throw DioException.receiveTimeout(
            timeout: const Duration(seconds: 15),
            requestOptions: o,
          );
        },
      },
    );

    Future<void> press(WidgetTester t) async {
      await t.tap(find.byKey(const ValueKey('chat-send')));
      await t.pumpAndSettle();
    }

    int sent(TestApp app) =>
        app.requestsTo('POST', '$_chats/$_lisa/messages').length;
    String typed(WidgetTester t) =>
        t.widget<TextField>(find.byType(TextField)).controller!.text;
    final lost = find.textContaining('This may have gone through');

    testPhone('and that arrived shows as sent', (t) async {
      final app = silent(_message('m2', 'Court 5'), () => true);
      await openLisa(t, app);
      await t.enterText(find.byType(TextField), 'Court 5');
      await t.pump();
      await press(t);
      expect(find.text('Court 5'), findsOneWidget);
      expect(typed(t), isEmpty);
      expect(lost, findsNothing);
      expect(sent(app), 1);
    });

    testPhone('and that can not be looked for stays typed, and is not sent '
        'again when it had arrived', (t) async {
      final app = silent(_message('m2', 'Court 5'), () => true);
      await openLisa(t, app);
      await t.enterText(find.byType(TextField), 'Court 5');
      await t.pump();
      reads = false;
      await press(t);
      expect(lost, findsOneWidget);
      expect(typed(t), 'Court 5');
      // Still no signal: it can't be known, so it isn't sent.
      await press(t);
      expect(sent(app), 1);
      reads = true;
      await press(t);
      expect(sent(app), 1);
      expect(typed(t), isEmpty);
      expect(find.text('Court 5'), findsOneWidget);
    });

    testPhone('and that never arrived goes with the next press', (t) async {
      var tries = 0;
      final app = silent(_message('m2', 'Court 5'), () => ++tries == 2);
      await openLisa(t, app);
      await t.enterText(find.byType(TextField), 'Court 5');
      await t.pump();
      await press(t);
      expect(lost, findsOneWidget);
      expect(typed(t), 'Court 5');
      await press(t);
      expect(sent(app), 2);
      expect(typed(t), isEmpty);
    });

    testPhone('is not taken for the booking page sent before', (t) async {
      messages = _cardMessages();
      final app = silent({}, () => false);
      await openLisa(t, app);
      await t.tap(find.byKey(const ValueKey('chat-add')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('add-booking-page')));
      await t.pumpAndSettle();
      expect(sent(app), 1);
      expect(lost, findsOneWidget);
    });
  });

  test('a refreshed chat keeps the earlier messages already loaded', () {
    ChatThread thread(List<String> ids, {String? earlier}) =>
        ChatThread.fromJson(
          _thread(
            earlier: earlier,
            messages: [for (final id in ids) _message(id, 'Message $id')],
          ),
        );
    List<String> ids(ChatThread t) => [for (final m in t.messages) m.id];

    // "Earlier messages" was tapped once: m1 and m2 came before the page.
    final shown = thread(['m1', 'm2', 'm3', 'm4'], earlier: 'm1');
    final fresh = shown.refreshedWith(
      thread(['m3', 'm4', 'm5'], earlier: 'm3'),
    );
    expect(ids(fresh), ['m1', 'm2', 'm3', 'm4', 'm5']);
    expect(fresh.earlier, 'm1');

    // The latest page starts where the shown one does: it is taken whole.
    final same = thread([
      'm3',
      'm4',
    ], earlier: 'm3').refreshedWith(thread(['m3', 'm4', 'm5'], earlier: 'm3'));
    expect(ids(same), ['m3', 'm4', 'm5']);
    expect(same.earlier, 'm3');

    // More than a page arrived: the latest page stands alone.
    final gap = shown.refreshedWith(thread(['m8', 'm9'], earlier: 'm8'));
    expect(ids(gap), ['m8', 'm9']);
    expect(gap.earlier, 'm8');

    // A sent message the live connection already brought is not added twice.
    final sent = ChatMessage.fromJson(_message('m4', 'Message m4'));
    expect(ids(shown.withMessage(sent)), ['m1', 'm2', 'm3', 'm4']);
  });

  testPhone('a message that arrives while the chat is open shows at once', (
    t,
  ) async {
    var arrived = false;
    final app = chatApp(
      replies: {
        ('GET', '$_chats/$_lisa'): (_) {
          final json = _thread();
          (json['conversation'] as Map)['unread'] = arrived ? 1 : 0;
          if (arrived) {
            (json['messages'] as List).add(
              _message('m-live', 'Running 5 minutes late.', mine: false),
            );
          }
          return jsonReply(200, json);
        },
      },
    );
    await openLisa(t, app);
    // The live connection is open while the chat is.
    expect(app.live.listening, {_lisa});
    expect(find.text('Running 5 minutes late.'), findsNothing);
    expect(app.requestsTo('POST', '$_chats/$_lisa/read'), isEmpty);
    // What was there already is found by moving through the chat.
    expect(t.takeAnnouncements(), isEmpty);

    arrived = true;
    app.live.signal(_lisa);
    await t.pumpAndSettle();
    expect(find.text('Running 5 minutes late.'), findsOneWidget);
    // It is on screen, so it is read.
    expect(app.requestsTo('POST', '$_chats/$_lisa/read'), hasLength(1));
    // A screen reader hears it, once.
    expect(t.takeAnnouncements().map((a) => a.message), [
      'Lisa: Running 5 minutes late.',
    ]);
    app.live.signal(_lisa);
    await t.pumpAndSettle();
    expect(t.takeAnnouncements(), isEmpty);

    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    await t.pump();
    expect(app.live.listening, isEmpty);
  });

  testPhone('a message that arrives under another screen stays silent', (
    t,
  ) async {
    var arrived = false;
    final app = chatApp(
      replies: {
        ('GET', '$_chats/$_lisa'): (_) => jsonReply(
          200,
          _thread(
            messages: [
              _message('m-1', 'On my way.'),
              if (arrived) _message('m-2', 'Thanks!', mine: false),
            ],
          ),
        ),
      },
    );
    await openLisa(t, app);
    await t.tap(find.byKey(const ValueKey('chat-menu')));
    await t.pumpAndSettle();
    arrived = true;
    app.live.signal(_lisa);
    await t.pumpAndSettle();
    expect(find.text('Thanks!'), findsOneWidget);
    expect(t.takeAnnouncements(), isEmpty);
  });

  testPhone('a screen reader hears "The student" for one with no name', (
    t,
  ) async {
    final h = t.ensureSemantics();
    final chat = _example('coach_conversation_cards') as Map;
    (chat['conversation'] as Map)['name'] = 'New student';
    await openLisa(
      t,
      chatApp(
        replies: {('GET', '$_chats/$_lisa'): (_) => jsonReply(200, chat)},
      ),
    );
    expect([
      for (final s in spoken(t)) s.words,
    ], contains(startsWith('The student: Can Chloe')));
    h.dispose();
  });

  testPhone('a screen reader hears who wrote each message', (t) async {
    final h = t.ensureSemantics();
    final app = chatApp(
      replies: {
        ('GET', '$_chats/$_lisa'): (_) =>
            jsonReply(200, _example('coach_conversation_cards')),
      },
    );
    await openLisa(t, app);
    final words = [
      for (final s in spoken(t))
        if (s.words.contains(RegExp('^(You:|Lisa:|8:4)'))) s.words,
    ];
    expect(words, [
      'Lisa: Can Chloe do Wednesday morning instead?\n8:30 am',
      startsWith("You: Chloe's serve\n"),
      '8:40 am',
      startsWith('You: Book a lesson with Daniel\n'),
      '8:41 am',
    ]);
    // The card's words and its tap are one stop.
    t.semantics.tap(find.semantics.byLabel(RegExp("You: Chloe's serve")));
    await t.pumpAndSettle();
    expect(
      app.requestsTo('GET', '/api/v1/coach/lessons/$_cardLesson'),
      isNotEmpty,
    );
    h.dispose();
  });

  testPhone('Seen shows as soon as the other person has read the chat', (
    t,
  ) async {
    var read = false;
    final app = chatApp(
      replies: {
        ('GET', '$_chats/$_lisa'): (_) => jsonReply(
          200,
          _thread(messages: [_message('m-1', 'On my way.')..['seen'] = read]),
        ),
      },
    );
    await openLisa(t, app);
    expect(find.words('8:45 am'), findsOneWidget);

    read = true;
    app.live.signal(_lisa);
    await t.pumpAndSettle();
    expect(find.words('8:45 am · Seen'), findsOneWidget);
  });

  testPhone('a change that fails to load leaves the chat as it was', (t) async {
    var fail = false;
    final app = chatApp(
      replies: {
        ('GET', '$_chats/$_lisa'): (_) =>
            fail ? errorReply(500, 'server_error') : jsonReply(200, _thread()),
      },
    );
    await openLisa(t, app);
    fail = true;
    app.live.signal(_lisa);
    await t.pumpAndSettle();
    expect(find.text('Great, see you at 11.'), findsOneWidget);
    expect(find.text("Couldn't load this chat."), findsNothing);
    expect(find.text('test message for server_error'), findsNothing);
  });

  testPhone("a chat that isn't this coach's leads to Messages", (t) async {
    final app = chatApp(
      replies: {
        ('GET', '$_chats/$_lisa'): (_) => errorReply(404, 'chat_not_found'),
      },
    );
    await openLisa(t, app);
    expect(find.text('test message for chat_not_found'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    await t.tap(find.text('Go to your messages'));
    await t.pumpAndSettle();
    expect(app.container.read(routerProvider).state.uri.path, Routes.messages);
  });

  testWidgets('on a computer the chats open beside the side menu', (t) async {
    t.view.physicalSize = const Size(1280, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = chatApp();
    await app.pump(t);
    await t.tap(find.text('Messages'));
    await t.pumpAndSettle();
    expect(find.text('Lisa Moh'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('chat-$_lisa')));
    await t.pumpAndSettle();
    expect(find.text('Great, see you at 11.'), findsOneWidget);
    // The side menu stays, with Messages lit.
    expect(find.text('Schedule'), findsOneWidget);
  });

  testPhone('words typed to one person never show in the chat with another a '
      'notice opens', (t) async {
    const marcus = '5f0c1a52-7d0e-4c0b-9a51-0d4b7f2c1a02';
    final app = chatApp(
      replies: {
        ('GET', '$_chats/$marcus'): (_) => jsonReply(200, _thread()),
        ('POST', '$_chats/$marcus/read'): (_) => jsonReply(200, {'unread': 0}),
      },
    );
    await app.pump(t);
    final router = app.container.read(routerProvider);
    // As a tapped notice or link does.
    router.go('/messages/chat/$_lisa');
    await t.pumpAndSettle();
    final box = find.byKey(const ValueKey('chat-text'));
    await t.enterText(box, 'Chloe was late again.');
    await t.pumpAndSettle();
    router.go('/messages/chat/$marcus');
    await t.pumpAndSettle();
    expect(t.widget<TextField>(box).controller!.text, isEmpty);
  });

  group('leaving before the answer', () {
    Future<void> home(WidgetTester t, TestApp app) => goTo(t, app, Routes.home);

    testPhone('a message refused is told', (t) async {
      final app = chatApp(
        replies: {
          ('POST', '$_chats/$_lisa/messages'): (_) =>
              errorReply(409, 'chat_blocked'),
        },
      );
      await openLisa(t, app);
      await t.enterText(find.byType(TextField), 'See you at 11.');
      await t.pump();
      await answeredAfter(t, app, find.byTooltip('Send'), () => home(t, app));
      expect(find.text('test message for chat_blocked'), findsOneWidget);
    });

    testPhone('Block refused is told', (t) async {
      final app = chatApp(
        replies: {
          ('POST', '$_chats/$_lisa/block'): (_) =>
              errorReply(409, 'chat_blocked'),
        },
      );
      await openLisa(t, app);
      await t.tap(find.byKey(const ValueKey('chat-menu')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('menu-block')));
      await t.pumpAndSettle();
      await answeredAfter(
        t,
        app,
        find.widgetWithText(OutlinedButton, 'Block Lisa'),
        () => home(t, app),
      );
      expect(find.text('test message for chat_blocked'), findsOneWidget);
    });

    for (final refuses in [false, true]) {
      testPhone('a report ${refuses ? 'refused' : 'sent'} is told', (t) async {
        final app = chatApp(
          replies: {
            ('POST', '$_chats/$_lisa/report'): (_) => refuses
                ? errorReply(422, 'invalid_report')
                : jsonReply(201, {'reported': true}),
          },
        );
        await openLisa(t, app);
        await t.tap(find.byKey(const ValueKey('chat-menu')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('menu-report')));
        await t.pumpAndSettle();
        await t.enterText(field('What happened?'), 'Rude messages.');
        await answeredAfter(
          t,
          app,
          find.text('Send to HiCoach'),
          () => startClosingSheet(t),
        );
        expect(
          find.text(
            refuses
                ? 'test message for invalid_report'
                : "Sent to HiCoach. We'll look at this chat.",
          ),
          findsOneWidget,
        );
        // Only the sheet closed.
        expect(find.text('Great, see you at 11.'), findsOneWidget);
      });
    }

    testPhone('a lesson sent as Back is tapped: the chat stays', (t) async {
      final app = chatApp(
        replies: {
          ('GET', '/api/v1/coach/students'): (_) => jsonReply(200, {
            'students': [
              {
                'learner_id': 'l-chloe',
                'payer_id': _lisaPerson,
                'name': 'Lisa Moh',
                'learner_name': 'Chloe',
                'line': 'Parent of Chloe',
                'for_child': true,
              },
            ],
          }),
          ('GET', '/api/v1/coach/lesson_links/check'): (_) =>
              jsonReply(200, checkJson()),
          ('POST', '$_chats/$_lisa/lesson_card'): (_) =>
              jsonReply(201, {'message': _cardMessages()[1]}),
        },
      );
      await openLisa(t, app);
      await t.tap(find.byKey(const ValueKey('chat-add')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('add-lesson')));
      await t.pumpAndSettle();
      await typeIn(t, 'Place', 'Condo court, East Coast');
      await answeredAfter(t, app, find.text('Send in chat'), () async {
        await t.tap(find.byTooltip('Back').last);
        await t.pump();
        await t.pump(const Duration(milliseconds: 50));
      });
      expect(find.text('Great, see you at 11.'), findsOneWidget);
      expect(find.text("Chloe's serve"), findsOneWidget);
    });
  });
}
