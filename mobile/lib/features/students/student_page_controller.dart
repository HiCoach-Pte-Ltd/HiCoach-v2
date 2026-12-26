import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/api_error.dart';
import '../../core/api/shows_answer.dart';
import '../../core/widgets/typed_text.dart';
import 'student_page_models.dart';

/// The save was refused: the note was changed since on another phone.
const noteChanged = 'note_changed';

/// One student's page, by learner id.
final studentPageProvider = AsyncNotifierProvider.autoDispose
    .family<StudentPageController, StudentPage, String>(
      StudentPageController.new,
    );

class StudentPageController extends AsyncNotifier<StudentPage>
    with ShowsAnswer<StudentPage> {
  StudentPageController(this.learnerId);

  final String learnerId;

  String get _path => '/api/v1/coach/students/$learnerId';

  /// Whether the note box holds words that are neither saved nor on their
  /// way: the box keeps this up to date, and leaving the page asks first
  /// (mayLeaveStudent).
  bool get noteUnsaved => _noteUnsaved;
  bool _noteUnsaved = false;
  set noteUnsaved(bool now) {
    _noteUnsaved = now;
    TypedText.askBeforeRefresh(this, unsaved: now);
  }

  /// Read again, the page keeps as much history as was shown, so the coach
  /// coming back from a lesson further down finds the list where it was.
  @override
  Future<StudentPage> build() async {
    ref.onDispose(() => TypedText.askBeforeRefresh(this, unsaved: false));
    final api = ref.watch(apiClientProvider);
    final shown = state.value?.history.length ?? 0;
    var page = StudentPage.fromJson(await api.get(_path));
    while (page.history.length < shown) {
      final next = page.nextPage;
      if (next == null) break;
      page = _adding(page, await _history(next));
    }
    return page;
  }

  /// Adds the next 20 history rows to the ones shown.
  Future<void> showMore() async {
    final page = state.value;
    final next = page?.nextPage;
    if (page == null || next == null) return;
    final more = await _history(next);
    if (!ref.mounted) return;
    state = AsyncData(_adding(state.value ?? page, more));
  }

  Future<HistoryPage> _history(int page) async => HistoryPage.fromJson(
    await ref
        .read(apiClientProvider)
        .get('$_path/history', query: {'page': '$page'}),
  );

  /// A lesson finished since the last page was read moves the rest down one,
  /// so a row already shown can come again: it is left out.
  static StudentPage _adding(StudentPage page, HistoryPage more) {
    final shown = {for (final row in page.history) row.id};
    return page.copyWith(
      history: [
        ...page.history,
        ...more.lessons.where((row) => !shown.contains(row.id)),
      ],
      nextPage: () => more.nextPage,
    );
  }

  /// Saves the note (blank removes it). Throws ApiError when it can't, so
  /// the screen keeps the typed text and says why. [shown] is the note on
  /// the page: changed since on another phone, nothing is saved, and the page
  /// then has the note there is now.
  Future<void> saveNote(String text, {required String shown}) async {
    final Map<String, dynamic> json;
    try {
      json = await ref
          .read(apiClientProvider)
          .put('$_path/note', body: {'text': text, 'shown': shown});
    } on ApiError catch (e) {
      if (e.code == noteChanged) _showNote(e.details);
      rethrow;
    }
    _showNote(json);
  }

  void _showNote(Map<String, dynamic> json) {
    // The coach may have left the page while it was saving.
    if (!ref.mounted) return;
    final note = json['note'];
    final page = state.value;
    if (page == null) return;
    showAnswer(
      page.copyWith(
        note: () =>
            note is Map<String, dynamic> ? StudentNote.fromJson(note) : null,
      ),
    );
  }
}
