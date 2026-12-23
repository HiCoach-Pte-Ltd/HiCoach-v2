import '../../core/models/json_fields.dart';
import '../chat/chat_models.dart';

// What GET /api/v1/student/chats answers (docs/api/README.md, "Chat with a
// coach"). Every sentence is written by the backend and shown as it is.

/// The coach a chat is with.
class ChatCoach {
  ChatCoach.fromJson(Map<String, dynamic> j)
    : slug = jsonString(j, 'slug'),
      name = jsonString(j, 'name'),
      firstName = jsonString(j, 'first_name'),
      photoUrl = jsonOptString(j, 'photo_url');

  /// Their address on hicoach.app, which names the chat.
  final String slug;
  final String name;
  final String firstName;
  final String? photoUrl;
}

/// One chat on the Messages tab.
class StudentChatRow {
  StudentChatRow.fromJson(Map<String, dynamic> j)
    : id = jsonString(j, 'id'),
      coach = ChatCoach.fromJson(jsonMap(j, 'coach')),
      unread = jsonInt(j, 'unread'),
      preview = jsonString(jsonMap(j, 'last_message'), 'preview'),
      when = jsonString(jsonMap(j, 'last_message'), 'when');

  final String id;
  final ChatCoach coach;
  final int unread;

  /// The last line as the list shows it: "You: ...", "HiCoach: ..." or the
  /// coach's words.
  final String preview;

  /// "8:30 am", "Yesterday", "Wed" or "5 Dec".
  final String when;
}

/// The Messages tab: every chat at once, the latest first, and the unread
/// total.
class StudentChatList {
  StudentChatList.fromJson(Map<String, dynamic> j)
    : chats = jsonList(j, 'chats', StudentChatRow.fromJson),
      unread = jsonInt(j, 'unread');

  final List<StudentChatRow> chats;
  final int unread;
}

/// The chat with one coach, as the screen shows it: the messages loaded so
/// far, the oldest first.
class StudentChat {
  const StudentChat({
    required this.coach,
    required this.replyLine,
    required this.conversationId,
    required this.messages,
    required this.earlier,
    required this.emptyLine,
    required this.blocked,
    required this.blockedLine,
    required this.canBlock,
    required this.canBook,
    required this.canWrite,
    required this.writeLine,
    required this.whatsappUrl,
  });

  final ChatCoach coach;

  /// "Usually replies within 1 hour", or null (nothing shows).
  final String? replyLine;

  /// Null until there is a chat, so nothing to listen to or report yet.
  final String? conversationId;
  final List<ChatMessage> messages;

  /// What to ask for to get the messages before these; null at the start.
  final String? earlier;

  /// "No messages yet. Ask Daniel a question, or message about a lesson."
  final String? emptyLine;
  final ChatBlock? blocked;

  /// What shows in place of the box to write in while [blocked].
  final String? blockedLine;

  /// Whether the menu offers "Block": not for a coach who closed their
  /// account.
  final bool canBlock;

  /// Whether the top of the chat has "Book": not for a coach who closed
  /// their account.
  final bool canBook;
  final bool canWrite;

  /// Why this login can't write here ("Add your WhatsApp number to
  /// send messages.").
  final String? writeLine;

  /// The coach's WhatsApp chat, for photos and videos; null when not offered.
  final String? whatsappUrl;

  /// As the API now has it ([fresh], the latest page), with the earlier
  /// messages already loaded kept in front.
  StudentChat refreshedWith(StudentChat fresh) =>
      switch (keepEarlier(messages, fresh.messages)) {
        null => fresh,
        final all => fresh._with(messages: all, earlier: earlier),
      };

  /// With an [older] page put in front.
  StudentChat withEarlier(StudentChat older) =>
      _with(messages: [...older.messages, ...messages], earlier: older.earlier);

  StudentChat _with({
    required List<ChatMessage> messages,
    required String? earlier,
  }) => StudentChat(
    coach: coach,
    replyLine: replyLine,
    conversationId: conversationId,
    messages: messages,
    earlier: earlier,
    emptyLine: emptyLine,
    blocked: blocked,
    blockedLine: blockedLine,
    canBlock: canBlock,
    canBook: canBook,
    canWrite: canWrite,
    writeLine: writeLine,
    whatsappUrl: whatsappUrl,
  );

  factory StudentChat.fromJson(Map<String, dynamic> j) => StudentChat(
    coach: ChatCoach.fromJson(jsonMap(j, 'coach')),
    replyLine: jsonOptString(j, 'reply_line'),
    conversationId: jsonOptString(j, 'conversation_id'),
    messages: jsonList(j, 'messages', ChatMessage.fromJson),
    earlier: jsonOptString(j, 'earlier'),
    emptyLine: jsonOptString(j, 'empty_line'),
    blocked: switch (jsonOptString(j, 'blocked')) {
      null => null,
      'by_you' => ChatBlock.byYou,
      'by_them' => ChatBlock.byThem,
      final other => throw FormatException(
        '"blocked" is not a known value: $other',
      ),
    },
    blockedLine: jsonOptString(j, 'blocked_line'),
    canBlock: jsonBool(j, 'can_block'),
    canBook: j.containsKey('can_book') && jsonBool(j, 'can_book'),
    canWrite: jsonBool(j, 'can_write'),
    writeLine: jsonOptString(j, 'write_line'),
    whatsappUrl: jsonOptString(j, 'whatsapp_url'),
  );
}
