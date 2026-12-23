import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/api_error.dart';
import '../../core/api/send_once.dart';
import '../../core/models/json_fields.dart';
import '../chat/chat_live.dart';
import '../chat/chat_models.dart' show ChatMessage, ownMessages;
import 'student_chat_models.dart';

const _chats = '/api/v1/student/chats';

/// The Messages tab. Dropped when the tab is left, so every visit starts from
/// the API; it sets the tab's unread number as it reads.
final studentChatListProvider = FutureProvider.autoDispose<StudentChatList>(
  retry: (_, _) => null,
  (ref) async {
    // A number that goes up is a message this list doesn't show yet.
    var loaded = false;
    ref.listen(unreadMessagesProvider, (before, count) {
      if (loaded && count > (before ?? count)) ref.invalidateSelf();
    });
    final list = StudentChatList.fromJson(
      await ref.watch(apiClientProvider).get(_chats),
    );
    if (ref.mounted) {
      ref.read(unreadMessagesProvider.notifier).set(list.unread);
    }
    loaded = true;
    return list;
  },
);

/// The chat with one coach, by the coach's address. Only the chat screen
/// watches it. Reading the latest page reads the chat; the screen then asks
/// for the new unread total. While there is a chat, the live connection is
/// open and the chat is asked for again on each signal, or every 20 seconds
/// while the connection can't be made (CableChatLive).
final studentChatProvider = AsyncNotifierProvider.autoDispose
    .family<StudentChatController, StudentChat, String>(
      StudentChatController.new,
      retry: (_, _) => null,
    );

class StudentChatController extends AsyncNotifier<StudentChat> {
  StudentChatController(this.slug);

  final String slug;

  String get _path => '$_chats/$slug';

  StreamSubscription<void>? _live;
  String? _liveFor;
  bool _refreshing = false;
  bool _changedMeanwhile = false;
  final _once = SendOnce();

  /// Read again (the app is back from the background), the chat opens a new
  /// live connection, also when it can't be read yet, and keeps the earlier
  /// messages already shown.
  @override
  Future<StudentChat> build() async {
    ref.onDispose(() {
      _live?.cancel();
      _live = null;
      _liveFor = null;
    });
    _listen(state.value?.conversationId);
    final chat = StudentChat.fromJson(
      await ref.watch(apiClientProvider).get(_path),
    );
    _listen(chat.conversationId);
    if (chat.conversationId != null) unawaited(_markRead());
    return state.value?.refreshedWith(chat) ?? chat;
  }

  /// Opens the live connection once there is a chat to listen to: the first
  /// message sent makes it.
  void _listen(String? conversationId) {
    if (conversationId == null || conversationId == _liveFor) return;
    _live?.cancel();
    _liveFor = conversationId;
    _live = ref
        .read(studentChatLiveProvider)
        .changes(conversationId)
        .listen((_) => unawaited(reload()));
  }

  /// Shows the chat as the API now has it, keeping the earlier messages
  /// loaded.
  void _show(StudentChat fresh) {
    final shown = state.value;
    state = AsyncData(shown == null ? fresh : shown.refreshedWith(fresh));
    _listen(fresh.conversationId);
  }

  /// Asks for the latest page again. One request at a time; a change during
  /// it is asked for after. A message from the coach or HiCoach that wasn't
  /// shown is read. A failure leaves what is shown.
  Future<void> reload() async {
    // Still loading for the first time: that answer will have it.
    if (state.value == null) return;
    if (_refreshing) {
      _changedMeanwhile = true;
      return;
    }
    _refreshing = true;
    try {
      do {
        _changedMeanwhile = false;
        final fresh = StudentChat.fromJson(
          await ref.read(apiClientProvider).get(_path),
        );
        if (!ref.mounted) return;
        final shown = {for (final m in state.value?.messages ?? []) m.id};
        final arrived = fresh.messages.any(
          (m) => !m.mine && !shown.contains(m.id),
        );
        _show(fresh);
        if (arrived) unawaited(_markRead());
      } while (_changedMeanwhile);
    } on ApiError {
      // Keep what is shown.
    } on FormatException {
      // Keep what is shown.
    } finally {
      _refreshing = false;
    }
  }

  /// The tab's number as the API now has it. A failure leaves it as it was.
  Future<void> _markRead() async {
    try {
      final answer = await ref
          .read(apiClientProvider)
          .post('$_path/read', asks: true);
      if (!ref.mounted) return;
      ref.read(unreadMessagesProvider.notifier).set(jsonInt(answer, 'unread'));
      ref.invalidate(studentChatListProvider);
    } on ApiError {
      // Nothing to show.
    } on FormatException {
      // Nothing to show.
    }
  }

  /// Sends [text]; the first message makes the chat. Throws what the API
  /// refuses with, for the screen to show.
  /// Sent once, also when its answer is lost.
  Future<void> send(String text) async {
    bool isIt(ChatMessage m) => m.card == null && m.text == text;
    final api = ref.read(apiClientProvider);
    final shown = state.value;
    Future<StudentChat> show(Future<Map<String, dynamic>> answer) async {
      final fresh = StudentChat.fromJson(await answer);
      if (!ref.mounted) return fresh;
      _show(fresh);
      // The Messages tab under this screen shows the new last line.
      ref.invalidate(studentChatListProvider);
      return fresh;
    }

    await _once(
      text,
      before: shown == null ? null : ownMessages(shown.messages, isIt),
      now: () async => ownMessages((await show(api.get(_path))).messages, isIt),
      send: () => show(api.post('$_path/messages', body: {'text': text})),
    );
  }

  /// "Report this chat": sends it to HiCoach and gives the API's notice.
  Future<String> report(String reason) async => jsonString(
    await ref
        .read(apiClientProvider)
        .post('$_path/report', body: {'reason': reason}),
    'notice',
  );

  /// Blocks the coach, or lifts the person's own block.
  Future<void> setBlocked(bool blocked) async {
    final api = ref.read(apiClientProvider);
    final answer = blocked
        ? await api.post('$_path/block')
        : await api.delete('$_path/block');
    final fresh = StudentChat.fromJson(answer);
    if (ref.mounted) _show(fresh);
  }

  /// Puts the page of messages before the ones shown in front of them.
  Future<void> loadEarlier() async {
    final shown = state.value;
    final before = shown?.earlier;
    if (shown == null || before == null) return;
    final older = StudentChat.fromJson(
      await ref.read(apiClientProvider).get(_path, query: {'before': before}),
    );
    final now = ref.mounted ? state.value : null;
    if (now != null) state = AsyncData(now.withEarlier(older));
  }
}
