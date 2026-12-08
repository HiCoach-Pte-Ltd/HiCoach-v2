import 'dart:ui' show AppLifecycleState, Size;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/providers.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/chat/chat_models.dart';
import 'package:material_ui/material_ui.dart' show TextField, ValueKey;

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../links/links_test.dart' show FakeSharing;

/// Sat 12 Dec 2026, 8:45 am Singapore time, as an instant.
final _saturdayMorning = DateTime.utc(2026, 12, 12, 0, 45);

/// Lisa's chat in the examples.
const _lisa = '5f0c1a52-7d0e-4c0b-9a51-0d4b7f2c1a01';
const _chats = '/api/v1/coach/conversations';

Map<String, dynamic> _example(String name) =>
    readExample(name)! as Map<String, dynamic>;

/// The chat example with its fields changed.
Map<String, dynamic> _thread({
  String? earlier,
  bool whatsapp = true,
  List<Object?>? messages,
}) {
  final json = _example('coach_conversation');
  json['earlier'] = earlier;
  if (!whatsapp) (json['conversation'] as Map)['whatsapp_url'] = null;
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
};

/// A signed-in coach on Home: the examples answer, and any of [replies] (by
/// method and path) answers instead.
TestApp chatApp({
  Map<(String, String), ResponseBody Function(RequestOptions)> replies =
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
      find.textContaining('once they have a lesson or a lesson link'),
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
    expect(find.text('8:45 am'), findsOneWidget);
    expect(find.text('6:20 pm · Seen'), findsNothing);
    expect(find.text('6:20 pm'), findsOneWidget);
    expect(
      t
          .widget<TextField>(find.byKey(const ValueKey('chat-text')))
          .controller!
          .text,
      isEmpty,
    );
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

  testPhone('photos and videos go to the other person on WhatsApp', (t) async {
    final sharing = FakeSharing();
    final app = chatApp(
      overrides: [sharingProvider.overrideWithValue(sharing)],
    );
    await openLisa(t, app);
    await t.tap(find.byKey(const ValueKey('chat-media')));
    await t.pumpAndSettle();
    expect(find.text('Send a photo or video on WhatsApp'), findsOneWidget);
    expect(
      find.text(
        'Chat here is for messages. Photos and videos go to Lisa on WhatsApp.',
      ),
      findsOneWidget,
    );
    await t.tap(find.text('Open WhatsApp'));
    await t.pumpAndSettle();
    expect(sharing.opened, [Uri.parse('https://wa.me/6591230006')]);
    expect(find.text('Open WhatsApp'), findsNothing);
  });

  testPhone('someone without a WhatsApp number has no WhatsApp to open', (
    t,
  ) async {
    final app = chatApp(
      replies: {
        ('GET', '$_chats/$_lisa'): (_) =>
            jsonReply(200, _thread(whatsapp: false)),
      },
    );
    await openLisa(t, app);
    await t.tap(find.byKey(const ValueKey('chat-media')));
    await t.pumpAndSettle();
    expect(
      find.textContaining("Lisa hasn't added a WhatsApp number yet"),
      findsOneWidget,
    );
    expect(find.text('Open WhatsApp'), findsNothing);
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
        'whatsapp_url': null,
        'unread': 0,
      },
      'messages': <Object?>[],
      'earlier': null,
    };
    final app = chatApp(
      replies: {
        ('GET', '$_chats/people'): (o) => jsonReply(200, {
          'people': o.queryParameters['query'] == 'chl' ? [lisa] : [alex, lisa],
        }),
        ('POST', _chats): (_) => jsonReply(201, newChat),
        ('GET', '$_chats/c-alex'): (_) => jsonReply(200, newChat),
      },
    );
    await openMessages(t, app);
    await t.tap(find.byKey(const ValueKey('messages-new')));
    await t.pumpAndSettle();
    expect(find.text('Alex Tan'), findsOneWidget);
    expect(find.text('Parent of Chloe'), findsOneWidget);

    // Found by a child's name.
    await t.enterText(find.byType(TextField), 'chl ');
    await t.pumpAndSettle();
    expect(find.text('Alex Tan'), findsNothing);
    expect(find.text('Lisa Moh'), findsOneWidget);
    await t.enterText(find.byType(TextField), '');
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

    arrived = true;
    app.live.signal(_lisa);
    await t.pumpAndSettle();
    expect(find.text('Running 5 minutes late.'), findsOneWidget);
    // It is on screen, so it is read.
    expect(app.requestsTo('POST', '$_chats/$_lisa/read'), hasLength(1));

    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    await t.pump();
    expect(app.live.listening, isEmpty);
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
    expect(find.text('8:45 am'), findsOneWidget);

    read = true;
    app.live.signal(_lisa);
    await t.pumpAndSettle();
    expect(find.text('8:45 am · Seen'), findsOneWidget);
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
}
