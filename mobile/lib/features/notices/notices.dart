import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/auth/session_controller.dart';
import '../../core/models/json_fields.dart';
import '../../core/offline/last_loaded.dart';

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

  /// The last [refresh] got no answer at all.
  bool noConnection = false;

  /// Counts the notices the server took as read: a number asked for before
  /// the last one may be older than the number that came with it.
  int get reads => _reads;
  int _reads = 0;

  void set(int count) {
    if (ref.mounted && count >= 0) state = count;
  }

  /// Tells the server a notice was opened, and takes the number it leaves.
  Future<void> markRead(String id) async {
    final answer = await ref
        .read(apiClientProvider)
        .post('$_notices/$id/read', asks: true);
    _reads++;
    set(jsonInt(answer, 'unread'));
  }

  /// Asks the API again, and tells [newsProvider] the mark that comes along
  /// and, on the student's side, the Messages tab its number (a coach's comes
  /// with the requests).
  /// A failure keeps the last number and gives false. Called without waiting
  /// (resume, a push), so it lets no error out.
  Future<bool> refresh() async {
    final reads = _reads;
    try {
      final answer = await ref.read(apiClientProvider).get('$_notices/unread');
      if (ref.mounted && reads != _reads) return await refresh();
      noConnection = false;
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
    } on Object catch (e) {
      noConnection = isNoConnection(e);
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
  ({String? screens, String? latest}) build() {
    ref.watch(
      sessionControllerProvider.select((s) => s is SignedIn ? s.user.id : null),
    );
    return (screens: null, latest: null);
  }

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
  /// loaded again (pulled down, a push, the app back at the front) isn't put
  /// under the newer list, where it may leave a gap.
  int _loads = 0;

  /// Read again, the list keeps as many notices as were shown, so someone
  /// further down stays where they were.
  @override
  Future<NoticeList> build() async {
    _loads++;
    final api = ref.watch(apiClientProvider);
    final unread = ref.read(unreadNoticesProvider.notifier);
    final reads = unread.reads;
    final shown = state.value?.notices.length ?? 0;
    var list = NoticeList.fromJson(await api.get(_notices));
    while (list.notices.length < shown) {
      final next = list.nextPage;
      if (next == null) break;
      list = _adding(list, await _page(next));
    }
    if (ref.mounted && reads == unread.reads) unread.set(list.unread);
    return list;
  }

  /// Adds the next page under the notices shown. If the list is read again
  /// meanwhile, the next page of the newer list is asked for instead.
  Future<void> loadMore() async {
    if (state.isLoading) {
      await future;
      if (!ref.mounted) return;
    }
    final page = state.value?.nextPage;
    if (page == null) return;
    final loads = _loads;
    final unread = ref.read(unreadNoticesProvider.notifier);
    final reads = unread.reads;
    final more = await _page(page);
    if (!ref.mounted) return;
    if (loads != _loads) return loadMore();
    // Read again after the wait: a row may have been opened meanwhile.
    final shown = state.value;
    if (shown == null) return;
    if (reads == unread.reads) unread.set(more.unread);
    state = AsyncData(_adding(shown, more));
  }

  Future<NoticeList> _page(int page) async => NoticeList.fromJson(
    await ref.read(apiClientProvider).get(_notices, query: {'page': '$page'}),
  );

  /// Leaves out a notice already there: one recorded since moves the pages
  /// along by one.
  static NoticeList _adding(NoticeList list, NoticeList more) {
    final shown = {for (final n in list.notices) n.id};
    return NoticeList(
      notices: [
        ...list.notices,
        ...more.notices.where((n) => !shown.contains(n.id)),
      ],
      nextPage: more.nextPage,
      unread: more.unread,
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
    // A list on its way may be from before this row was read: it starts over.
    final reading = state.isLoading;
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
      if (ref.mounted && (reading || state.isLoading)) ref.invalidateSelf();
    } on Object {
      if (ref.mounted) ref.invalidateSelf();
      await unread.refresh();
    }
  }
}
