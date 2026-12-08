import '../../core/models/json_fields.dart';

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
  });

  final String id;
  final String text;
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

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
    id: jsonString(j, 'id'),
    text: jsonString(j, 'text'),
    sender: ChatSender.parse(jsonString(j, 'sent_by')),
    mine: jsonBool(j, 'mine'),
    from: jsonOptString(j, 'from'),
    time: jsonString(j, 'time'),
    day: jsonString(j, 'day'),
    seen: jsonBool(j, 'seen'),
  );
}

/// A chat: who it is with and the messages loaded so far, the oldest first.
class ChatThread {
  const ChatThread({
    required this.id,
    required this.name,
    required this.line,
    required this.whatsappUrl,
    required this.unread,
    required this.messages,
    required this.earlier,
  });

  final String id;
  final String name;
  final String? line;

  /// The other person's WhatsApp chat, or null if they gave no number.
  final String? whatsappUrl;
  final int unread;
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
  ChatThread refreshedWith(ChatThread fresh) {
    if (fresh.messages.isEmpty) return fresh;
    final at = messages.indexWhere((m) => m.id == fresh.messages.first.id);
    // The latest page starts where these do, or after a gap: it stands alone.
    if (at <= 0) return fresh;
    return fresh._with(
      messages: [...messages.take(at), ...fresh.messages],
      earlier: earlier,
    );
  }

  /// With an [older] page put in front.
  ChatThread withEarlier(ChatThread older) =>
      _with(messages: [...older.messages, ...messages], earlier: older.earlier);

  ChatThread _with({
    required List<ChatMessage> messages,
    required String? earlier,
  }) => ChatThread(
    id: id,
    name: name,
    line: line,
    whatsappUrl: whatsappUrl,
    unread: unread,
    messages: messages,
    earlier: earlier,
  );

  factory ChatThread.fromJson(Map<String, dynamic> j) {
    final chat = jsonMap(j, 'conversation');
    return ChatThread(
      id: jsonString(chat, 'id'),
      name: jsonString(chat, 'name'),
      line: jsonOptString(chat, 'line'),
      whatsappUrl: jsonOptString(chat, 'whatsapp_url'),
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
