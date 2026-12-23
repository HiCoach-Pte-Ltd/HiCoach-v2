import '../../core/models/json_fields.dart';
import '../../core/models/line_names.dart';

/// Whose message it is (docs/requirements.md, "Chat, 8 Dec 2026"). A staff
/// message is shown as from HiCoach.
enum ChatSender {
  coach('coach'),
  student('student'),
  staff('staff');

  const ChatSender(this.wire);

  final String wire;

  static ChatSender parse(String wire) => values.firstWhere(
    (s) => s.wire == wire,
    orElse: () =>
        throw FormatException('"sent_by" is not a known sender: $wire'),
  );
}

/// One chat in the Messages list, as the API sends it.
class ChatPreview {
  const ChatPreview({
    required this.id,
    required this.name,
    required this.line,
    required this.unread,
    required this.lastText,
    required this.lastSender,
    required this.lastWhen,
  });

  final String id;
  final String name;

  /// "Parent of Chloe", or null.
  final String? line;
  final int unread;
  final String lastText;
  final ChatSender lastSender;

  /// "8:30 am", "Yesterday", "Wed" or "5 Dec".
  final String lastWhen;

  /// The last message as the list shows it: the coach's own starts "You:",
  /// HiCoach's "HiCoach:".
  String get preview => switch (lastSender) {
    ChatSender.coach => 'You: $lastText',
    ChatSender.staff => 'HiCoach: $lastText',
    ChatSender.student => lastText,
  };

  factory ChatPreview.fromJson(Map<String, dynamic> j) {
    final last = jsonMap(j, 'last_message');
    return ChatPreview(
      id: jsonString(j, 'id'),
      name: jsonString(j, 'name'),
      line: jsonOptString(j, 'line'),
      unread: jsonInt(j, 'unread'),
      lastText: jsonString(last, 'text'),
      lastSender: ChatSender.parse(jsonString(last, 'sent_by')),
      lastWhen: jsonString(last, 'when'),
    );
  }
}

/// The Messages tab: the chats so far loaded, the next page if there is one,
/// and the total unread.
class ChatList {
  const ChatList({
    required this.chats,
    required this.nextPage,
    required this.unread,
  });

  final List<ChatPreview> chats;
  final int? nextPage;
  final int unread;

  factory ChatList.fromJson(Map<String, dynamic> j) => ChatList(
    chats: jsonList(j, 'conversations', ChatPreview.fromJson),
    nextPage: jsonOptInt(j, 'next_page'),
    unread: jsonInt(j, 'unread'),
  );
}

/// A message that is a card: a lesson to confirm, or the coach's booking page.
class ChatCard {
  const ChatCard({
    required this.lesson,
    required this.title,
    required this.lines,
    required this.status,
    required this.statusLine,
    required this.lessonId,
    required this.url,
    this.code,
    this.webUrl,
  });

  /// A lesson card; false for the booking page card.
  final bool lesson;

  /// "Chloe's serve", or "Book a lesson with Daniel".
  final String title;

  /// Under the title: the lesson's time, place and price, or the page's
  /// address.
  final List<String> lines;

  /// A lesson card's state: "open", "confirmed" or "closed". Null on a
  /// booking page card.
  final String? status;

  /// "Waiting for Lisa to confirm", "Confirmed", "Declined", "Cancelled" or "No
  /// longer open".
  final String? statusLine;

  /// The lesson a lesson card opens; null once it is deleted.
  final String? lessonId;
  final String? url;

  /// The student's chat only: a lesson card's link code, which the app's own
  /// screen for the link opens; null on a booking page card and once the
  /// lesson is gone.
  final String? code;

  /// The student's chat only: the lesson link or the booking page on
  /// hicoach.app.
  final String? webUrl;

  factory ChatCard.fromJson(Map<String, dynamic> j) {
    final kind = jsonString(j, 'kind');
    if (kind != 'lesson' && kind != 'booking_page') {
      throw FormatException('"kind" is not a known card: $kind');
    }
    final lines = j['lines'];
    if (lines is! List || lines.any((l) => l is! String)) {
      throw FormatException('"lines" must be a list of text, got $lines');
    }
    return ChatCard(
      lesson: kind == 'lesson',
      title: jsonString(j, 'title'),
      lines: lines.cast<String>(),
      status: jsonOptString(j, 'status'),
      statusLine: jsonOptString(j, 'status_line'),
      lessonId: jsonOptString(j, 'lesson_id'),
      url: jsonOptString(j, 'url'),
      // The coach's chat has neither.
      code: j.containsKey('code') ? jsonOptString(j, 'code') : null,
      webUrl: j.containsKey('web_url') ? jsonOptString(j, 'web_url') : null,
    );
  }
}

/// The latest page of a chat ([fresh]) with the earlier messages already
/// shown before it kept in front, or null when the latest page stands alone
/// (it starts where [shown] does, or after a gap).
List<ChatMessage>? keepEarlier(
  List<ChatMessage> shown,
  List<ChatMessage> fresh,
) {
  if (fresh.isEmpty) return null;
  final at = shown.indexWhere((m) => m.id == fresh.first.id);
  if (at <= 0) return null;
  return [...shown.take(at), ...fresh];
}

/// The ids of a person's own [messages] that [isIt] knows.
Set<String> ownMessages(
  List<ChatMessage> messages,
  bool Function(ChatMessage message) isIt,
) => {
  for (final m in messages)
    if (m.mine && isIt(m)) m.id,
};

/// One message on the chat screen.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.text,
    required this.sender,
    required this.mine,
    required this.from,
    required this.time,
    required this.day,
    required this.seen,
    required this.card,
    this.parts = const [],
  });

  final String id;
  final String text;

  /// [text] cut at its links; empty when it has none. The server says what is
  /// a link.
  final List<({String text, bool link})> parts;
  final ChatSender sender;
  final bool mine;

  /// "HiCoach" on a staff message, else null.
  final String? from;

  /// "8:30 am".
  final String time;

  /// "Today", "Yesterday" or "Thu 10 Dec": shown once above a day's messages.
  final String day;

  /// The other person has read it (only ever true on the coach's last one).
  final bool seen;

  /// Set when the message is a card; [text] is then its one-line summary.
  final ChatCard? card;

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
    id: jsonString(j, 'id'),
    text: jsonString(j, 'text'),
    sender: ChatSender.parse(jsonString(j, 'sent_by')),
    mine: jsonBool(j, 'mine'),
    from: jsonOptString(j, 'from'),
    time: jsonString(j, 'time'),
    day: jsonString(j, 'day'),
    seen: jsonBool(j, 'seen'),
    card: switch (jsonOptMap(j, 'card')) {
      null => null,
      final card => ChatCard.fromJson(card),
    },
    parts: [
      for (final part in j['parts'] as List? ?? const [])
        (
          text: jsonString(part as Map<String, dynamic>, 'text'),
          link: jsonBool(part, 'link'),
        ),
    ],
  );
}

/// A block on a chat, as the coach sees it.
enum ChatBlock {
  /// The coach blocked the other person, and can unblock.
  byYou,

  /// The other person blocked the coach.
  byThem,
}

/// A chat: who it is with and the messages loaded so far, the oldest first.
class ChatThread {
  const ChatThread({
    required this.id,
    required this.personId,
    required this.name,
    required this.line,
    required this.whatsappUrl,
    required this.blocked,
    required this.blockedLine,
    required this.canBlock,
    required this.unread,
    required this.messages,
    required this.earlier,
  });

  final String id;

  /// The login the coach chats with: a lesson card is for a student they
  /// pay for.
  final String personId;
  final String name;
  final String? line;

  /// The other person's WhatsApp chat, or null if they gave no number.
  final String? whatsappUrl;

  /// Who has blocked whom, if anyone. While set, nobody can send.
  final ChatBlock? blocked;

  /// The API's own words in place of the box to write in: a person who
  /// closed their account. Null for a block, whose words the app has.
  final String? blockedLine;

  /// Whether the menu offers "Block": not for a person who closed their
  /// account, whom nobody can write to anyway.
  final bool canBlock;
  final int unread;

  /// "Lisa", for "Block Lisa" and the like.
  String get firstName => firstNameOf(name);
  final List<ChatMessage> messages;

  /// What to ask for to get the messages before these; null at the start.
  final String? earlier;

  /// With [message] added at the end (the coach just sent it). Once only:
  /// the live connection may have brought it already.
  ChatThread withMessage(ChatMessage message) =>
      messages.any((m) => m.id == message.id)
      ? this
      : _with(messages: [...messages, message], earlier: earlier);

  /// As the API now has it ([fresh], the latest page), with the earlier
  /// messages already loaded kept in front.
  ChatThread refreshedWith(ChatThread fresh) =>
      switch (keepEarlier(messages, fresh.messages)) {
        null => fresh,
        final all => fresh._with(messages: all, earlier: earlier),
      };

  /// With an [older] page put in front.
  ChatThread withEarlier(ChatThread older) =>
      _with(messages: [...older.messages, ...messages], earlier: older.earlier);

  ChatThread _with({
    required List<ChatMessage> messages,
    required String? earlier,
  }) => ChatThread(
    id: id,
    personId: personId,
    name: name,
    line: line,
    whatsappUrl: whatsappUrl,
    blocked: blocked,
    blockedLine: blockedLine,
    canBlock: canBlock,
    unread: unread,
    messages: messages,
    earlier: earlier,
  );

  factory ChatThread.fromJson(Map<String, dynamic> j) {
    final chat = jsonMap(j, 'conversation');
    return ChatThread(
      id: jsonString(chat, 'id'),
      personId: jsonString(chat, 'person_id'),
      name: jsonString(chat, 'name'),
      line: jsonOptString(chat, 'line'),
      whatsappUrl: jsonOptString(chat, 'whatsapp_url'),
      blocked: switch (jsonOptString(chat, 'blocked')) {
        null => null,
        'by_you' => ChatBlock.byYou,
        'by_them' => ChatBlock.byThem,
        final other => throw FormatException(
          '"blocked" is not a known value: $other',
        ),
      },
      blockedLine: jsonOptString(chat, 'blocked_line'),
      // A server from before accounts could close doesn't send it.
      canBlock: !chat.containsKey('can_block') || jsonBool(chat, 'can_block'),
      unread: jsonInt(chat, 'unread'),
      messages: jsonList(j, 'messages', ChatMessage.fromJson),
      earlier: jsonOptString(j, 'earlier'),
    );
  }
}

/// Someone the coach can start a chat with.
class ChatPerson {
  const ChatPerson({
    required this.id,
    required this.name,
    required this.line,
    required this.chatId,
  });

  final String id;
  final String name;
  final String? line;

  /// The chat the coach already has with them, or null.
  final String? chatId;

  factory ChatPerson.fromJson(Map<String, dynamic> j) => ChatPerson(
    id: jsonString(j, 'id'),
    name: jsonString(j, 'name'),
    line: jsonOptString(j, 'line'),
    chatId: jsonOptString(j, 'conversation_id'),
  );
}
