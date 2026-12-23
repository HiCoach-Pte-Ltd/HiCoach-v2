import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/auth/session_controller.dart';
import '../../core/models/json_fields.dart';

const _notices = '/api/v1/notifications';

/// One row of the list of notices (`GET /api/v1/notifications`; slice 8,
/// piece 12). Every word is the server's: [when] is "8:40 am",
/// "Yesterday" or "5 Dec", and [address] opens as a tapped push's does.
class Notice {
  const Notice({
    required this.id,
    required this.when,
    required this.title,
    required this.body,
    required this.address,
    required this.read,
  });

  factory Notice.fromJson(Map<String, dynamic> j) => Notice(
    id: jsonString(j, 'id'),
    when: jsonString(j, 'when'),
    title: jsonString(j, 'title'),
    body: jsonString(j, 'body'),
    address: jsonString(j, 'address'),
    read: jsonBool(j, 'read'),
  );

  final String id;
  final String when;
  final String title;
  final String body;
  final String address;
  final bool read;

  Notice get markedRead => Notice(
    id: id,
    when: when,
    title: title,
    body: body,
    address: address,
    read: true,
  );
}

class NoticeList {
  const NoticeList({
    required this.notices,
    required this.nextPage,
    required this.unread,
  });

  factory NoticeList.fromJson(Map<String, dynamic> j) => NoticeList(
    notices: jsonList(j, 'notifications', Notice.fromJson),
    nextPage: jsonOptInt(j, 'next_page'),
    unread: jsonInt(j, 'unread'),
  );

  final List<Notice> notices;
  final int? nextPage;
  final int unread;
}

/// How many notices the login hasn't read, as the API last said: the bell's
/// number on both Homes. Lives for the whole session, as the Messages
/// number does; the app never counts it. Asked for when a Home opens, when
/// the app comes back to the front and when a push arrives while it is open
/// (PushOpening).
final unreadNoticesProvider = NotifierProvider<UnreadNotices, int>(
  UnreadNotices.new,
);

class UnreadNotices extends Notifier<int> {
  @override
  int build() {
    // A new sign-in starts from nothing.
    ref.watch(sessionControllerProvider);
    return 0;
  }

  void set(int count) {
    if (ref.mounted && count >= 0) state = count;
  }

  /// Tells the server a notice was opened, and takes the number it leaves.
  Future<void> markRead(String id) async {
    final answer = await ref.read(apiClientProvider).post('$_notices/$id/read');
    set(jsonInt(answer, 'unread'));
  }

  /// Asks the API again, and tells [newsProvider] the mark that comes along
  /// and, on the student's side, the Messages tab its number (a coach's comes
  /// with the requests).
  /// A failure keeps the last number and gives false. Called without waiting
  /// (resume, a push), so it lets no error out.
  Future<bool> refresh() async {
    try {
      final answer = await ref.read(apiClientProvider).get('$_notices/unread');
      set(jsonInt(answer, 'unread'));
      // Newer than the number: a backend from before it sends none.
      if (ref.mounted && answer.containsKey('news_mark')) {
        ref.read(newsProvider.notifier).came(jsonString(answer, 'news_mark'));
      }
      if (ref.mounted && answer.containsKey('unread_messages')) {
        final session = ref.read(sessionControllerProvider);
        if (session is SignedIn && session.side == Side.student) {
          ref
              .read(unreadMessagesProvider.notifier)
              .set(jsonInt(answer, 'unread_messages'));
        }
      }
      return true;
    } on Object {
      return false;
    }
  }
}

/// The mark that changes with each new notice for the login
/// (docs/api/README.md, `news_mark`): how the app in a browser, which has no
/// push, knows that something happened. It comes with a coach's requests and
/// with the bell's number. Looked at once a minute, by RequestsAlarm for a
/// coach and AppFrame for a student. Null when the server sends none.
final newsProvider =
    NotifierProvider<News, ({String? screens, String? latest})>(News.new);

/// `screens` is the mark the open screens were last read with, `latest` the
/// newest one. They are kept apart because the requests and the bell's number
/// are also read on their own, and the rest is then still old. For a coach
/// `readLessonsAgain` starts this afresh, as it reads them all: the next mark
/// is then the screens' own, so a push isn't followed by a second read.
class News extends Notifier<({String? screens, String? latest})> {
  @override
  ({String? screens, String? latest}) build() => (screens: null, latest: null);

  void came(String? mark) =>
      state = (screens: state.screens ?? mark, latest: mark);

  /// Whether there is news the open screens don't have yet.
  bool get waiting =>
      state.screens != null &&
      state.latest != null &&
      state.screens != state.latest;

  void screensRead() => state = (screens: state.latest, latest: state.latest);
}

/// The "Notifications" list, newest first. Dropped when the screen goes, so
/// each visit starts from the API.
final noticesProvider =
    AsyncNotifierProvider.autoDispose<NoticesController, NoticeList>(
      NoticesController.new,
      // A failure shows Try again rather than retrying unseen.
      retry: (_, _) => null,
    );

class NoticesController extends AsyncNotifier<NoticeList> {
  /// Counts the loads from page 1, so a page asked for before the list was
  /// loaded again (pulled down, a push, the app back at the front) is dropped
  /// rather than put under the newer list.
  int _loads = 0;

  @override
  Future<NoticeList> build() async {
    _loads++;
    final list = NoticeList.fromJson(
      await ref.watch(apiClientProvider).get(_notices),
    );
    if (ref.mounted) ref.read(unreadNoticesProvider.notifier).set(list.unread);
    return list;
  }

  /// Adds the next page under the notices shown, leaving out any already
  /// there (a notice recorded since moves the pages along by one).
  Future<void> loadMore() async {
    final page = state.value?.nextPage;
    if (page == null) return;
    final loads = _loads;
    final more = NoticeList.fromJson(
      await ref.read(apiClientProvider).get(_notices, query: {'page': '$page'}),
    );
    if (!ref.mounted || loads != _loads) return;
    // Read again after the wait: a row may have been opened meanwhile.
    final shown = state.value;
    if (shown == null) return;
    ref.read(unreadNoticesProvider.notifier).set(more.unread);
    final ids = {for (final n in shown.notices) n.id};
    state = AsyncData(
      NoticeList(
        notices: [
          ...shown.notices,
          ...more.notices.where((n) => !ids.contains(n.id)),
        ],
        nextPage: more.nextPage,
        unread: more.unread,
      ),
    );
  }

  /// A row was opened: it shows read at once, and the server is told. The
  /// screen may be gone by the time it answers (the row opened the other
  /// side), so the bell's number is set through what was read beforehand.
  /// If the server didn't take it, the list (while it is shown) and the
  /// number are asked for again, so the row shows unread again. Called
  /// without waiting, so it lets no error out.
  Future<void> markRead(Notice notice) async {
    if (notice.read) return;
    final shown = state.value;
    if (shown != null) {
      state = AsyncData(
        NoticeList(
          notices: [
            for (final n in shown.notices) n.id == notice.id ? n.markedRead : n,
          ],
          nextPage: shown.nextPage,
          unread: shown.unread,
        ),
      );
    }
    final unread = ref.read(unreadNoticesProvider.notifier);
    try {
      await unread.markRead(notice.id);
    } on Object {
      if (ref.mounted) ref.invalidateSelf();
      await unread.refresh();
    }
  }
}
