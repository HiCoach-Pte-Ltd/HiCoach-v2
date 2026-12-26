import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/providers.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/widgets/typed_text.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/chat/chat_models.dart' show ChatBlock;
import 'package:hi_coach/features/student_side/student_chat_models.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../links/links_test.dart' show FakeSharing, field, typeIn;

// The Messages tab and the chat with a coach, for a student or parent, on the
// API's example answers (docs/api/examples/student_chat*.json).

const _chats = '/api/v1/student/chats';
const _daniel = '$_chats/daniel-reyes';
const _danielChat = '5f0c1a52-7d0e-4c0b-9a51-0d4b7f2c1a01';

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

/// Daniel's chat with its fields changed.
Map<String, dynamic> _chat([Map<String, dynamic> changes = const {}]) => {
  ..._example('chat'),
  ...changes,
};

Map<String, dynamic> _message(
  String id,
  String text, {
  bool mine = false,
  String time = '9:00 am',
  String day = 'Today',
}) => {
  'id': id,
  'text': text,
  'sent_by': mine ? 'student' : 'coach',
  'mine': mine,
  'from': null,
  'sent_at': '2026-12-12T09:00:00+08:00',
  'time': time,
  'day': day,
  'seen': false,
  'card': null,
};

/// Daniel's chat with [message] added at the end.
Map<String, dynamic> _withMessage(Map<String, dynamic> message) => _chat({
  'messages': [...(_example('chat')['messages'] as List), message],
});

/// A refusal in the API's shape, with its own sentence.
ResponseBody _refusal(int status, String code, String message) =>
    jsonReply(status, {
      'error': {'code': code, 'message': message},
    });

/// A parent's phone on Home. Any of [replies] (by method and path) answers
/// first; the examples answer the rest.
TestApp _app({
  Map<(String, String), FutureOr<ResponseBody> Function(RequestOptions)>
      replies =
      const {},
  List<Override> overrides = const [],
}) => TestApp(
  token: 'tok',
  overrides: overrides,
  reply: (o) {
    final own = replies[(o.method, o.path)];
    if (own != null) return own(o);
    return switch ((o.method, o.path)) {
      (_, '/api/v1/me') => jsonReply(200, {
        'user': userJson(sides: ['student']),
      }),
      ('GET', '/api/v1/student/home') => jsonReply(200, _example('home')),
      ('GET', '/api/v1/student/lessons') => jsonReply(200, {
        'lessons': <Object?>[],
      }),
      ('GET', _chats) => jsonReply(200, _example('chats')),
      ('GET', _daniel) => jsonReply(200, _chat()),
      ('POST', '$_daniel/read') => jsonReply(200, {'unread': 0}),
      _ => errorReply(404, 'not_found'),
    };
  },
);

void testPhone(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    t.view.physicalSize = const Size(390, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await body(t);
  });
}

String _at(TestApp app) => app.container.read(routerProvider).state.uri.path;

List<RequestOptions> _sent(TestApp app, String method, String path) => [
  for (final r in app.adapter.requests)
    if (r.method == method && r.path == path) r,
];

/// From Home to the Messages tab.
Future<void> _openMessages(WidgetTester t, TestApp app) async {
  await app.pump(t);
  await t.tap(find.text('Messages'));
  await t.pumpAndSettle();
}

/// Straight to Daniel's chat, over Home.
Future<void> _openDaniel(WidgetTester t, TestApp app) async {
  await app.pump(t);
  app.container.read(routerProvider).push(Routes.studentChat('daniel-reyes'));
  await t.pumpAndSettle();
}

Finder get _box => find.byKey(const ValueKey('chat-text'));
Finder get _send => find.byKey(const ValueKey('chat-send'));

Future<void> _menu(WidgetTester t, String key) async {
  await t.tap(find.byKey(const ValueKey('chat-menu')));
  await t.pumpAndSettle();
  await t.tap(find.byKey(ValueKey(key)));
  await t.pumpAndSettle();
}

void main() {
  test('the examples parse', () {
    final list = StudentChatList.fromJson(_example('chats'));
    expect(list.chats.map((c) => c.coach.name), ['Daniel Reyes', 'Mei Tan']);
    expect(list.chats.map((c) => c.unread), [2, 0]);
    expect(list.chats.first.preview, 'HiCoach: Court 3 today.');
    expect(list.unread, 2);

    final chat = StudentChat.fromJson(_example('chat'));
    expect(chat.coach.slug, 'daniel-reyes');
    expect(chat.conversationId, _danielChat);
    expect(chat.messages, hasLength(4));
    expect(chat.messages.last.card?.code, 'K7QM4-XP2RD');
    expect(chat.messages[2].card?.webUrl, 'https://hicoach.app/daniel-reyes');
    expect(chat.canWrite, isTrue);
    expect(chat.blocked, isNull);
    expect(chat.whatsappUrl, 'https://wa.me/6591230001');
  });

  group('Messages tab', () {
    testPhone('lists each chat with its last line, when and unread count', (
      t,
    ) async {
      final app = _app();
      await _openMessages(t, app);
      expect(_at(app), Routes.studentMessages);
      expect(find.text('Daniel Reyes'), findsOneWidget);
      expect(find.text('HiCoach: Court 3 today.'), findsOneWidget);
      expect(find.text('8:40 am'), findsOneWidget);
      expect(find.text('Mei Tan'), findsOneWidget);
      expect(find.text('You: Thanks.'), findsOneWidget);
      expect(find.text('Thu'), findsOneWidget);
      // Daniel's two unread, on his row and on the tab.
      expect(find.text('2'), findsWidgets);
      expect(find.bySemanticsLabel('Messages, 2 unread'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('chat-daniel-reyes')));
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentChat('daniel-reyes'));
    });

    testPhone('with no chats and no coach, leads to Find a coach', (t) async {
      final app = _app(
        replies: {
          ('GET', '/api/v1/student/home'): (_) => jsonReply(200, {
            ..._example('home'),
            'find_coach': {
              'title': 'No lessons yet',
              'line': "Find a coach, or open your coach's link.",
              'button': 'Find a coach',
            },
          }),
          ('GET', _chats): (_) =>
              jsonReply(200, {'chats': <Object?>[], 'unread': 0}),
        },
      );
      await _openMessages(t, app);
      await t.tap(find.text('Find a coach'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentFind);
    });

    testPhone('with no chats, says how one starts', (t) async {
      final app = _app(
        replies: {
          ('GET', _chats): (_) =>
              jsonReply(200, {'chats': <Object?>[], 'unread': 0}),
        },
      );
      await _openMessages(t, app);
      expect(find.text('No messages yet'), findsOneWidget);
      expect(
        find.text(
          'To write to a coach, tap Message on one of your lessons or on '
          'their card on Home.',
        ),
        findsOneWidget,
      );
      // The list's own number wins over Home's.
      expect(find.bySemanticsLabel('Messages, 2 unread'), findsNothing);
      expect(app.container.read(unreadMessagesProvider), 0);
    });

    testPhone('a failed list says so, and Try again asks again', (t) async {
      var fail = true;
      final app = _app(
        replies: {
          ('GET', _chats): (_) => fail
              ? errorReply(500, 'server_error')
              : jsonReply(200, _example('chats')),
        },
      );
      await _openMessages(t, app);
      expect(find.text("Couldn't load your messages."), findsOneWidget);
      fail = false;
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.text('Daniel Reyes'), findsOneWidget);
    });

    testPhone('the tab number goes down once a chat is read', (t) async {
      final app = _app();
      await app.pump(t);
      // Home's number.
      expect(find.bySemanticsLabel('Messages, 2 unread'), findsOneWidget);
      app.container
          .read(routerProvider)
          .push(Routes.studentChat('daniel-reyes'));
      await t.pumpAndSettle();
      expect(_sent(app, 'POST', '$_daniel/read'), hasLength(1));
      expect(app.container.read(unreadMessagesProvider), 0);
    });
  });

  group('the chat', () {
    testPhone('shows the coach, the messages by day, Seen and HiCoach by '
        'name', (t) async {
      final app = _app();
      await _openDaniel(t, app);
      expect(find.text('Daniel Reyes'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('HiCoach'), findsOneWidget);
      expect(find.text('Hi both, HiCoach here.'), findsOneWidget);
      expect(find.text('Great, see you at 11.'), findsOneWidget);
      expect(find.text('8:30 am · Seen'), findsOneWidget);
      expect(find.text("Chloe's serve"), findsOneWidget);
      expect(find.text('Send a photo or video on WhatsApp'), findsOneWidget);
      // Listening only while the chat shows.
      expect(app.live.listening, {_danielChat});
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(app.live.listening, isEmpty);
    });

    testPhone('the coach reply line shows under the name', (t) async {
      final app = _app(
        replies: {
          ('GET', _daniel): (_) =>
              jsonReply(200, _chat({'reply_line': 'Usually replies in 1 h'})),
        },
      );
      await _openDaniel(t, app);
      expect(find.text('Usually replies in 1 h'), findsOneWidget);
    });

    testPhone('Accept on a lesson card opens the app screen for its link', (
      t,
    ) async {
      final app = _app();
      await _openDaniel(t, app);
      await t.tap(find.widgetWithText(FilledButton, 'Accept'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentLink('K7QM4-XP2RD'));
    });

    testPhone("a link to a coach's page opens it in the app", (t) async {
      const link = 'https://hicoach.app/daniel-reyes';
      final app = _app(
        replies: {
          ('GET', _daniel): (_) => jsonReply(
            200,
            _chat({
              'messages': [
                {
                  ...(_example('chat')['messages'] as List).first as Map,
                  'text': link,
                  'parts': [
                    {'text': link, 'link': true},
                  ],
                },
              ],
            }),
          ),
        },
      );
      await _openDaniel(t, app);
      await t.tap(find.text(link));
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentBook('daniel-reyes'));
    });

    testPhone('back from the lesson a card opened, the card no longer asks '
        'for an answer already given', (t) async {
      final answered = [
        for (final m in _example('chat')['messages'] as List)
          if ((m as Map)['card'] case {'status': 'open'} && final Map card)
            {
              ...m,
              'card': {
                ...card,
                'status': 'confirmed',
                'status_line': 'Accepted',
              },
            }
          else
            m,
      ];
      var confirmed = false;
      final app = _app(
        replies: {
          ('GET', _daniel): (_) => jsonReply(
            200,
            confirmed ? _chat({'messages': answered}) : _chat({}),
          ),
        },
      );
      await _openDaniel(t, app);
      await t.tap(find.widgetWithText(FilledButton, 'Accept'));
      await t.pumpAndSettle();
      confirmed = true;
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Accept'), findsNothing);
      expect(find.text('Accepted'), findsOneWidget);
    });

    testPhone('a confirmed lesson offers See the lesson; one without a code '
        'opens hicoach.app', (t) async {
      final sharing = FakeSharing();
      final messages = [..._example('chat')['messages'] as List];
      final last = Map<String, dynamic>.of(
        messages.last as Map<String, dynamic>,
      );
      last['card'] = {
        ...last['card'] as Map,
        'status': 'confirmed',
        'status_line': 'Accepted',
        'code': null,
      };
      messages[messages.length - 1] = last;
      final app = _app(
        overrides: [sharingProvider.overrideWithValue(sharing)],
        replies: {
          ('GET', _daniel): (_) =>
              jsonReply(200, _chat({'messages': messages})),
        },
      );
      await _openDaniel(t, app);
      expect(find.text('Accept'), findsNothing);
      expect(find.text('Accepted'), findsOneWidget);
      await t.tap(find.text('See the lesson'));
      await t.pumpAndSettle();
      expect(sharing.opened, [Uri.parse('https://hicoach.app/l/K7QM4-XP2RD')]);
    });

    testPhone('the booking page card opens the app booking screen', (t) async {
      final app = _app();
      await _openDaniel(t, app);
      await t.tap(find.text('Open booking page'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentBook('daniel-reyes'));
    });

    testPhone('sending clears the box and shows the message', (t) async {
      final app = _app(
        replies: {
          ('POST', '$_daniel/messages'): (_) => jsonReply(
            200,
            _withMessage(_message('m9', 'See you Wed.', mine: true)),
          ),
        },
      );
      await _openDaniel(t, app);
      await t.enterText(_box, '  See you Wed. ');
      await t.pump();
      await t.tap(_send);
      await t.pumpAndSettle();
      final sent = _sent(app, 'POST', '$_daniel/messages');
      expect(sent.single.data, {'text': 'See you Wed.'});
      expect(t.widget<TextField>(_box).controller!.text, isEmpty);
      expect(find.text('See you Wed.'), findsOneWidget);
      // A screen reader hears it went: the new message isn't read by itself.
      expect(t.takeAnnouncements().map((a) => a.message), ['Sent']);
    });

    testPhone('a message half typed is there when they come back, until they '
        'sign out', (t) async {
      final app = _app();
      await _openDaniel(t, app);
      await t.enterText(_box, 'Shall we');
      expect(TypedText.asksBeforeRefresh, isTrue);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(_box, findsNothing);
      app.container
          .read(routerProvider)
          .push(Routes.studentChat('daniel-reyes'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(_box).controller!.text, 'Shall we');
      expect(_sent(app, 'POST', '$_daniel/messages'), isEmpty);

      app.container.read(sessionControllerProvider.notifier).signOut().ignore();
      await t.pumpAndSettle();
      expect(_box, findsNothing);
      expect(TypedText.asksBeforeRefresh, isFalse);
    });

    testPhone('a message whose answer is lost is sent once', (t) async {
      var arrived = false;
      final app = _app(
        replies: {
          ('GET', _daniel): (_) => jsonReply(
            200,
            arrived
                ? _withMessage(_message('m9', 'See you Wed.', mine: true))
                : _chat(),
          ),
          ('POST', '$_daniel/messages'): (o) {
            arrived = true;
            throw DioException.receiveTimeout(
              timeout: const Duration(seconds: 15),
              requestOptions: o,
            );
          },
        },
      );
      await _openDaniel(t, app);
      await t.enterText(_box, 'See you Wed.');
      await t.pump();
      await t.tap(_send);
      await t.pumpAndSettle();
      expect(find.text('See you Wed.'), findsOneWidget);
      expect(t.widget<TextField>(_box).controller!.text, isEmpty);
      expect(find.textContaining("answer didn't arrive"), findsNothing);
      expect(_sent(app, 'POST', '$_daniel/messages'), hasLength(1));
    });

    testPhone('a refusal shows its sentence and keeps what was typed', (
      t,
    ) async {
      final app = _app(
        replies: {
          ('POST', '$_daniel/messages'): (_) =>
              _refusal(422, 'invalid_message', 'Type a message.'),
        },
      );
      await _openDaniel(t, app);
      await t.enterText(_box, 'Hello');
      await t.pump();
      await t.tap(_send);
      await t.pumpAndSettle();
      expect(find.text('Type a message.'), findsOneWidget);
      expect(t.widget<TextField>(_box).controller!.text, 'Hello');
    });

    testPhone('what is typed while a message is on its way stays in the box', (
      t,
    ) async {
      final gate = Completer<void>();
      final app = _app(
        replies: {
          ('POST', '$_daniel/messages'): (_) async {
            await gate.future;
            return jsonReply(
              200,
              _withMessage(_message('m9', 'Hello', mine: true)),
            );
          },
        },
      );
      await _openDaniel(t, app);
      await t.enterText(_box, 'Hello');
      await t.pump();
      await t.tap(_send);
      await t.pump();
      await t.enterText(_box, 'Hello and thanks');
      gate.complete();
      await t.pumpAndSettle();
      expect(t.widget<TextField>(_box).controller!.text, 'and thanks');
    });

    testPhone('a message that got there though its answer was lost leaves the '
        'box', (t) async {
      var taken = false;
      final app = _app(
        replies: {
          ('GET', _daniel): (_) => jsonReply(
            200,
            taken ? _withMessage(_message('m9', 'Hello', mine: true)) : _chat(),
          ),
          // It is saved a moment after the answer broke.
          ('POST', '$_daniel/messages'): (_) =>
              _refusal(502, 'server_error', 'Something went wrong.'),
        },
      );
      await _openDaniel(t, app);
      await t.enterText(_box, 'Hello');
      await t.pump();
      await t.tap(_send);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(_box).controller!.text, 'Hello');
      expect(find.text('Something went wrong.'), findsOneWidget);

      taken = true;
      app.live.signal(app.live.listening.single);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(_box).controller!.text, isEmpty);
      expect(find.text('Something went wrong.'), findsNothing);
      expect(_sent(app, 'POST', '$_daniel/messages'), hasLength(1));
    });

    testPhone('a second tap while sending does nothing', (t) async {
      final gate = Completer<void>();
      final app = _app(
        replies: {
          ('POST', '$_daniel/messages'): (_) async {
            await gate.future;
            return jsonReply(
              200,
              _withMessage(_message('m9', 'Hello', mine: true)),
            );
          },
        },
      );
      await _openDaniel(t, app);
      await t.enterText(_box, 'Hello');
      await t.pump();
      await t.tap(_send);
      await t.pump();
      await t.tap(_send, warnIfMissed: false);
      await t.pump();
      gate.complete();
      await t.pumpAndSettle();
      expect(_sent(app, 'POST', '$_daniel/messages'), hasLength(1));
    });

    testPhone('blocked by you: the line, and Unblock opens the box again', (
      t,
    ) async {
      final app = _app(
        replies: {
          ('GET', _daniel): (_) => jsonReply(
            200,
            _chat({
              'blocked': 'by_you',
              'blocked_line': 'You blocked Daniel. Unblock to send a message.',
            }),
          ),
          ('DELETE', '$_daniel/block'): (_) => jsonReply(200, _chat()),
        },
      );
      await _openDaniel(t, app);
      expect(
        find.text('You blocked Daniel. Unblock to send a message.'),
        findsOneWidget,
      );
      expect(_box, findsNothing);
      await t.tap(find.byKey(const ValueKey('chat-unblock')));
      await t.pumpAndSettle();
      expect(_sent(app, 'DELETE', '$_daniel/block'), hasLength(1));
      expect(_box, findsOneWidget);
    });

    testPhone('blocked by them: the line, with no Unblock', (t) async {
      final app = _app(
        replies: {
          ('GET', _daniel): (_) => jsonReply(
            200,
            _chat({
              'blocked': 'by_them',
              'blocked_line': "You can't send messages in this chat.",
            }),
          ),
        },
      );
      await _openDaniel(t, app);
      expect(
        find.text("You can't send messages in this chat."),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('chat-unblock')), findsNothing);
      expect(_box, findsNothing);
    });

    testPhone(
      'a coach who closed their account: the chat is read, and the menu '
      'has no Block',
      (t) async {
        const line =
            'Daniel is no longer on HiCoach. You can still read this chat, '
            'but no new messages can be sent.';
        final app = _app(
          replies: {
            ('GET', _daniel): (_) => jsonReply(
              200,
              _chat({
                'blocked': 'by_them',
                'blocked_line': line,
                'can_block': false,
                'can_book': false,
                'can_write': false,
              }),
            ),
          },
        );
        await _openDaniel(t, app);
        expect(find.text(line), findsOneWidget);
        expect(_box, findsNothing);
        expect(find.byKey(const ValueKey('chat-book')), findsNothing);
        await t.tap(find.byKey(const ValueKey('chat-menu')));
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('menu-report')), findsOneWidget);
        expect(find.byKey(const ValueKey('menu-block')), findsNothing);
        expect(find.byKey(const ValueKey('menu-unblock')), findsNothing);
      },
    );

    testPhone("Book at the top opens the app's booking screen", (t) async {
      final app = _app();
      await _openDaniel(t, app);
      expect(
        find.bySemanticsLabel('Book a lesson with Daniel Reyes'),
        findsOneWidget,
      );
      await t.tap(find.text('Book'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentBook('daniel-reyes'));
    });

    testPhone('with large text on a small phone Book is an icon and nothing '
        'overflows', (t) async {
      t.view.physicalSize = const Size(320, 700);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await _openDaniel(t, _app());
      expect(find.byTooltip('Book a lesson with Daniel Reyes'), findsOneWidget);
      expect(find.text('Book'), findsNothing);
      expect(t.takeException(), isNull);
    });

    testPhone('Block from the menu asks first, then shows the blocked line', (
      t,
    ) async {
      final app = _app(
        replies: {
          ('POST', '$_daniel/block'): (_) => jsonReply(
            200,
            _chat({
              'blocked': 'by_you',
              'blocked_line': 'You blocked Daniel. Unblock to send a message.',
            }),
          ),
        },
      );
      await _openDaniel(t, app);
      await _menu(t, 'menu-block');
      expect(find.text('Block Daniel?'), findsOneWidget);
      await t.tap(find.widgetWithText(OutlinedButton, 'Block Daniel'));
      await t.pumpAndSettle();
      expect(_sent(app, 'POST', '$_daniel/block'), hasLength(1));
      expect(
        find.text('You blocked Daniel. Unblock to send a message.'),
        findsOneWidget,
      );
    });

    testPhone('the question to block closed by a tap above it blocks nobody', (
      t,
    ) async {
      final app = _app();
      await _openDaniel(t, app);
      await _menu(t, 'menu-block');
      expect(find.text('Block Daniel?'), findsOneWidget);
      await t.tapAt(const Offset(195, 20));
      await t.pumpAndSettle();
      expect(find.text('Block Daniel?'), findsNothing);
      expect(_sent(app, 'POST', '$_daniel/block'), isEmpty);
    });

    testPhone('with no number: the line, and a button to add it, after which '
        'the chat can be written in', (t) async {
      var added = false;
      final app = _app(
        replies: {
          ('GET', _daniel): (_) => jsonReply(
            200,
            added
                ? _chat()
                : _chat({
                    'can_write': false,
                    'write_line': 'Add your WhatsApp number to send messages.',
                  }),
          ),
        },
      );
      await _openDaniel(t, app);
      expect(
        find.text('Add your WhatsApp number to send messages.'),
        findsOneWidget,
      );
      expect(_box, findsNothing);
      await t.tap(find.text('Add your WhatsApp number'));
      await t.pumpAndSettle();
      final router = app.container.read(routerProvider);
      expect(router.state.uri.path, Routes.studentNumber);

      added = true;
      router.pop();
      await t.pumpAndSettle();
      expect(_box, findsOneWidget);
    });

    testPhone('Report sends what happened and shows the notice; a refusal '
        'shows its sentence', (t) async {
      var refuse = true;
      final app = _app(
        replies: {
          ('POST', '$_daniel/report'): (_) => refuse
              ? _refusal(
                  422,
                  'invalid_report',
                  'Say what happened, in up to 500 characters.',
                )
              : jsonReply(200, {
                  'notice': "Sent to HiCoach. We'll look at this chat.",
                }),
        },
      );
      await _openDaniel(t, app);
      await _menu(t, 'menu-report');
      await typeIn(t, 'What happened?', 'Rude messages.');
      await t.tap(find.text('Send to HiCoach'));
      await t.pumpAndSettle();
      expect(
        find.text('Say what happened, in up to 500 characters.'),
        findsOneWidget,
      );
      refuse = false;
      await t.tap(find.text('Send to HiCoach'));
      await t.pumpAndSettle();
      expect(_sent(app, 'POST', '$_daniel/report').last.data, {
        'reason': 'Rude messages.',
      });
      expect(find.text("Sent to HiCoach. We'll look at this chat."), findsOne);
      expect(field('What happened?'), findsNothing);
    });

    testPhone('Earlier messages puts the page before in front', (t) async {
      final app = _app(
        replies: {
          ('GET', _daniel): (o) => o.queryParameters['before'] == 'c1'
              ? jsonReply(
                  200,
                  _chat({
                    'messages': [
                      _message('old', 'Last week we said Wed.', day: 'Mon'),
                    ],
                    'earlier': null,
                  }),
                )
              : jsonReply(200, _chat({'earlier': 'c1'})),
        },
      );
      await _openDaniel(t, app);
      expect(find.text('Last week we said Wed.'), findsNothing);
      await t.tap(find.text('Earlier messages'));
      await t.pumpAndSettle();
      expect(find.text('Last week we said Wed.'), findsOneWidget);
      expect(find.text('Earlier messages'), findsNothing);
      // They are above, not new.
      expect(t.takeAnnouncements(), isEmpty);
      expect(
        t.getTopLeft(find.text('Last week we said Wed.')).dy,
        lessThan(t.getTopLeft(find.text('Hi both, HiCoach here.')).dy),
      );
    });

    testPhone("Daniel's answer arrives while open, and is read", (t) async {
      var answered = false;
      final app = _app(
        replies: {
          ('GET', _daniel): (_) => jsonReply(
            200,
            answered
                ? _withMessage(_message('m9', 'Court 3, see you.'))
                : _chat(),
          ),
        },
      );
      await _openDaniel(t, app);
      expect(_sent(app, 'POST', '$_daniel/read'), hasLength(1));
      answered = true;
      app.live.signal(_danielChat);
      await t.pumpAndSettle();
      expect(find.text('Court 3, see you.'), findsOneWidget);
      expect(_sent(app, 'POST', '$_daniel/read'), hasLength(2));
      expect(t.takeAnnouncements().map((a) => a.message), [
        'Daniel: Court 3, see you.',
      ]);

      // A signal with nothing new from Daniel is not read again.
      app.live.signal(_danielChat);
      await t.pumpAndSettle();
      expect(_sent(app, 'POST', '$_daniel/read'), hasLength(2));
    });

    testPhone('before the first message: the empty line, no menu, nothing '
        'read', (t) async {
      final app = _app(
        replies: {
          ('GET', _daniel): (_) => jsonReply(
            200,
            _chat({
              'conversation_id': null,
              'messages': <Object?>[],
              'empty_line': 'No messages yet. Say hello to Daniel.',
            }),
          ),
        },
      );
      await _openDaniel(t, app);
      expect(find.text('No messages yet. Say hello to Daniel.'), findsOne);
      expect(find.byKey(const ValueKey('chat-menu')), findsNothing);
      expect(_sent(app, 'POST', '$_daniel/read'), isEmpty);
      expect(app.live.listening, isEmpty);
    });

    testPhone("a chat that isn't theirs shows the API's sentence and the way "
        'to Messages', (t) async {
      final app = _app(
        replies: {
          ('GET', _daniel): (_) =>
              _refusal(404, 'not_found', "That chat isn't one of yours."),
        },
      );
      await _openDaniel(t, app);
      expect(find.text("That chat isn't one of yours."), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      await t.tap(find.text('Go to your messages'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentMessages);
    });
  });

  group('Message opens the app chat', () {
    testPhone('from the coach on Home', (t) async {
      final app = _app();
      await app.pump(t);
      await t.tap(find.widgetWithText(OutlinedButton, 'Message'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentChat('daniel-reyes'));
      expect(find.text('Great, see you at 11.'), findsOneWidget);
    });

    testPhone('Book and Message sit side by side, and one above the other '
        'with large text', (t) async {
      final app = _app();
      await app.pump(t);
      final book = find.widgetWithText(FilledButton, 'Book');
      final message = find.widgetWithText(OutlinedButton, 'Message');
      expect(t.getTopLeft(book).dy, t.getTopLeft(message).dy);

      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(t.getTopLeft(message).dy, greaterThan(t.getBottomLeft(book).dy));
      // "Message" stays on one line.
      expect(
        t.getSize(find.text('Message')).height,
        lessThan(2 * t.getSize(find.text('Book')).height),
      );
    });

    testPhone('not for a coach who is switched off', (t) async {
      final home = _example('home');
      final coach =
          Map<String, dynamic>.of(
              (home['coaches'] as List).first as Map<String, dynamic>,
            )
            ..['closed_line'] =
                "This coach isn't taking bookings on HiCoach right now.";
      home['coaches'] = [coach];
      final app = _app(
        replies: {('GET', '/api/v1/student/home'): (_) => jsonReply(200, home)},
      );
      await app.pump(t);
      expect(
        find.text("This coach isn't taking bookings on HiCoach right now."),
        findsOneWidget,
      );
      expect(find.widgetWithText(OutlinedButton, 'Message'), findsNothing);
    });

    testPhone("beside it on a lesson, the coach's page", (t) async {
      final app = _app(
        replies: {
          ('GET', '/api/v1/student/lessons/l1'): (_) =>
              jsonReply(200, _example('lesson')),
        },
      );
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.studentLesson('l1'));
      await t.pumpAndSettle();
      await t.tap(find.text("Daniel's page"));
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentBook('daniel-reyes'));
    });

    testPhone("not from a lesson whose coach's chat can't be opened", (
      t,
    ) async {
      final lesson = _example('lesson');
      final buttons = lesson['buttons'] as Map<String, dynamic>;
      final app = _app(
        replies: {
          ('GET', '/api/v1/student/lessons/l1'): (_) => jsonReply(200, {
            ...lesson,
            'buttons': {...buttons, 'message': null},
          }),
          ('GET', '/api/v1/student/lessons/l2'): (_) => jsonReply(200, {
            ...lesson,
            // A server from before it was sent.
            'buttons': {...buttons}
              ..remove('message')
              ..remove('coach_page'),
          }),
        },
      );
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.studentLesson('l1'));
      await t.pumpAndSettle();
      expect(find.text('Move lesson'), findsOneWidget);
      expect(find.text('Message'), findsNothing);
      app.container.read(routerProvider).go(Routes.studentLesson('l2'));
      await t.pumpAndSettle();
      expect(find.text('Message'), findsOneWidget);
      expect(find.text("Daniel's page"), findsNothing);
    });

    testPhone("from a lesson's page", (t) async {
      final app = _app(
        replies: {
          ('GET', '/api/v1/student/lessons/l1'): (_) =>
              jsonReply(200, _example('lesson')),
        },
      );
      await app.pump(t);
      app.container.read(routerProvider).push(Routes.studentLesson('l1'));
      await t.pumpAndSettle();
      await t.tap(find.text('Message'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentChat('daniel-reyes'));
    });
  });

  test('ChatBlock values the student chat reads', () {
    expect(
      StudentChat.fromJson(_chat({'blocked': 'by_them'})).blocked,
      ChatBlock.byThem,
    );
    expect(
      () => StudentChat.fromJson(_chat({'blocked': 'maybe'})),
      throwsFormatException,
    );
  });

  testPhone('words typed to one coach never show in the chat with another a '
      'notice opens', (t) async {
    final app = _app(
      replies: {
        ('GET', '$_chats/mei-tan'): (_) => jsonReply(200, _chat()),
        ('POST', '$_chats/mei-tan/read'): (_) => jsonReply(200, {'unread': 0}),
      },
    );
    await app.pump(t);
    // As a tapped notice or link does.
    app.container.read(routerProvider).go(Routes.studentChat('daniel-reyes'));
    await t.pumpAndSettle();
    await t.enterText(_box, 'Can Chloe come at 9 instead?');
    await t.pumpAndSettle();
    app.container.read(routerProvider).go(Routes.studentChat('mei-tan'));
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentChat('mei-tan'));
    expect(find.text('Can Chloe come at 9 instead?'), findsNothing);
    expect(_box, findsOneWidget);
  });
}
