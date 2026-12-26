import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_error.dart';
import '../../core/api/send_once.dart';
import '../../core/models/json_fields.dart';
import '../links/link_models.dart' show notEverybodyLine;
import 'chat_live.dart';
import 'chat_models.dart';

const _chats = '/api/v1/coach/conversations';

/// The Messages tab. Dropped when the tab is left, so every visit starts from
/// the API. Reload with `ref.invalidate(chatListProvider)`.
final chatListProvider =
    AsyncNotifierProvider.autoDispose<ChatListController, ChatList>(
      ChatListController.new,
    );

class ChatListController extends AsyncNotifier<ChatList> {
  /// Read again, the list keeps as many chats as were shown, so a coach
  /// further down stays where they were.
  @override
  Future<ChatList> build() async {
    final api = ref.watch(apiClientProvider);
    // A number that goes up is a message this list doesn't show yet.
    ref.listen(unreadMessagesProvider, (before, count) {
      if (state.isLoading || count <= (before ?? count)) return;
      ref.invalidateSelf();
    });
    final shown = state.value?.chats.length ?? 0;
    var list = ChatList.fromJson(await api.get(_chats));
    while (list.chats.length < shown) {
      final next = list.nextPage;
      if (next == null) break;
      list = _adding(list, await _page(next));
    }
    if (ref.mounted) ref.read(unreadMessagesProvider.notifier).set(list.unread);
    return list;
  }

  /// Adds the next page of chats under the ones shown.
  Future<void> loadMore() async {
    final shown = state.value;
    final page = shown?.nextPage;
    if (shown == null || page == null) return;
    final more = await _page(page);
    if (!ref.mounted) return;
    state = AsyncData(_adding(state.value ?? shown, more));
  }

  Future<ChatList> _page(int page) async => ChatList.fromJson(
    await ref.read(apiClientProvider).get(_chats, query: {'page': '$page'}),
  );

  /// A message since the last page was read moves the rest down one, so a
  /// chat already shown can come again: it is left out.
  static ChatList _adding(ChatList list, ChatList more) {
    final shown = {for (final chat in list.chats) chat.id};
    return ChatList(
      chats: [
        ...list.chats,
        ...more.chats.where((chat) => !shown.contains(chat.id)),
      ],
      nextPage: more.nextPage,
      unread: more.unread,
    );
  }
}

/// One chat, by its id. Loading it tells the API the coach has read it: the
/// screen is the only thing that watches this. While it is watched the live
/// connection is open, and the chat is asked for again each time the server
/// says it changed.
final chatThreadProvider = AsyncNotifierProvider.autoDispose
    .family<ChatThreadController, ChatThread, String>(ChatThreadController.new);

class ChatThreadController extends AsyncNotifier<ChatThread> {
  ChatThreadController(this.id);

  final String id;

  String get _path => '$_chats/$id';

  bool _refreshing = false;
  bool _changedMeanwhile = false;
  final _once = SendOnce();

  /// Read again (the app is back from the background), the chat opens a new
  /// live connection and keeps the earlier messages already shown.
  @override
  Future<ChatThread> build() async {
    final live = ref
        .watch(chatLiveProvider)
        .changes(id)
        .listen((_) => unawaited(_refresh()));
    ref.onDispose(live.cancel);
    final thread = ChatThread.fromJson(
      await ref.watch(apiClientProvider).get(_path),
    );
    if (thread.unread > 0) unawaited(_markRead());
    return state.value?.refreshedWith(thread) ?? thread;
  }

  /// The server says the chat changed: shows it as the API now has it. One
  /// request at a time; a change during it is asked for after. A failure
  /// leaves what is shown, and the next change tries again.
  Future<void> _refresh() async {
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
        final fresh = ChatThread.fromJson(
          await ref.read(apiClientProvider).get(_path),
        );
        if (!ref.mounted) return;
        final shown = state.value;
        if (shown != null) state = AsyncData(shown.refreshedWith(fresh));
        if (fresh.unread > 0) unawaited(_markRead());
      } while (_changedMeanwhile);
    } on ApiError {
      // Keep what is shown.
    } on FormatException {
      // Keep what is shown.
    } finally {
      _refreshing = false;
    }
  }

  /// A failure leaves the count as it was; the next visit tries again.
  Future<void> _markRead() async {
    try {
      final answer = await ref
          .read(apiClientProvider)
          .post('$_path/read', asks: true);
      if (!ref.mounted) return;
      ref.read(unreadMessagesProvider.notifier).set(jsonInt(answer, 'unread'));
      ref.invalidate(chatListProvider);
    } on ApiError {
      // Nothing to show.
    } on FormatException {
      // Nothing to show.
    }
  }

  /// Sends [text] and shows it at the end of the chat. Throws what the API
  /// refuses with, for the screen to show.
  Future<void> send(String text) => _post('messages', {
    'text': text,
  }, (m) => m.card == null && m.text == text);

  /// Sends the card that opens the coach's booking page.
  Future<void> sendBookingPage() => _post('messages', {
    'card': 'booking_page',
  }, (m) => m.card?.lesson == false);

  /// Sends a lesson as a card: [form] is what New lesson collected.
  Future<void> sendLesson(Map<String, dynamic> form) =>
      _post('lesson_card', form, (m) => m.card?.lesson == true);

  /// Sends one message, once also when its answer is lost: [isIt] knows it in
  /// the chat.
  Future<void> _post(
    String to,
    Map<String, dynamic> body,
    bool Function(ChatMessage message) isIt,
  ) {
    final api = ref.read(apiClientProvider);
    final shown = state.value;
    return _once(
      // Not the price a lesson showed: read again, it is the same lesson.
      '$to ${jsonEncode({...body}..remove('shown'))}',
      before: shown == null ? null : ownMessages(shown.messages, isIt),
      now: () async {
        final fresh = ChatThread.fromJson(await api.get(_path));
        if (ref.mounted) {
          final shown = state.value;
          state = AsyncData(shown == null ? fresh : shown.refreshedWith(fresh));
          ref.invalidate(chatListProvider);
        }
        return ownMessages(fresh.messages, isIt);
      },
      send: () async => _sent(await api.post('$_path/$to', body: body)),
    );
  }

  /// Shows the message the API made at the end of the chat.
  void _sent(Map<String, dynamic> answer) {
    final message = ChatMessage.fromJson(jsonMap(answer, 'message'));
    if (!ref.mounted) return;
    final shown = state.value;
    if (shown != null) state = AsyncData(shown.withMessage(message));
    // The Messages tab under this screen shows the new last message.
    ref.invalidate(chatListProvider);
  }

  /// "Report this chat": sends it to HiCoach with what the coach wrote.
  Future<void> report(String reason) async {
    await ref
        .read(apiClientProvider)
        .post('$_path/report', body: {'reason': reason});
  }

  /// Blocks the other person, or lifts the coach's own block.
  Future<void> setBlocked(bool blocked) async {
    final api = ref.read(apiClientProvider);
    final answer = blocked
        ? await api.post('$_path/block')
        : await api.delete('$_path/block');
    final fresh = ChatThread.fromJson(answer);
    if (!ref.mounted) return;
    final shown = state.value;
    state = AsyncData(shown == null ? fresh : shown.refreshedWith(fresh));
  }

  /// Puts the page of messages before the ones shown in front of them.
  Future<void> loadEarlier() async {
    final shown = state.value;
    final before = shown?.earlier;
    if (shown == null || before == null) return;
    final older = ChatThread.fromJson(
      await ref.read(apiClientProvider).get(_path, query: {'before': before}),
    );
    if (ref.mounted) state = AsyncData(shown.withEarlier(older));
  }
}

/// Who the coach can start a chat with, by what is typed in the search box
/// ('' for everyone), and the line that says when that isn't everybody.
final chatPeopleProvider = FutureProvider.autoDispose
    .family<({List<ChatPerson> people, String? rest}), String>((
      ref,
      query,
    ) async {
      final api = ref.watch(apiClientProvider);
      // A name typed goes in the body, out of the address, which servers log.
      final answer = query.isEmpty
          ? await api.get('$_chats/people')
          : await api.post(
              '$_chats/people',
              body: {'query': query},
              asks: true,
            );
      final people = jsonList(answer, 'people', ChatPerson.fromJson);
      return (
        people: people,
        rest: notEverybodyLine(answer, shown: people.length),
      );
    });

/// Opens the chat with a person, or with whoever pays for a lesson, and
/// returns its id. It is the same chat every time.
Future<String> openChat(
  ApiClient api, {
  String? personId,
  String? lessonId,
}) async {
  final answer = await api.post(
    _chats,
    body: {'person_id': ?personId, 'lesson_id': ?lessonId},
  );
  return jsonString(jsonMap(answer, 'conversation'), 'id');
}
