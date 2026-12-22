import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import 'student_page_models.dart';

/// One student's page, by learner id.
final studentPageProvider = AsyncNotifierProvider.autoDispose
    .family<StudentPageController, StudentPage, String>(
      StudentPageController.new,
    );

class StudentPageController extends AsyncNotifier<StudentPage> {
  StudentPageController(this.learnerId);

  final String learnerId;

  String get _path => '/api/v1/coach/students/$learnerId';

  /// Whether the note box holds words that are neither saved nor on their
  /// way: the box keeps this up to date, and leaving the page asks first
  /// (mayLeaveStudent).
  bool noteUnsaved = false;

  @override
  Future<StudentPage> build() async =>
      StudentPage.fromJson(await ref.watch(apiClientProvider).get(_path));

  /// Adds the next 20 history rows to the ones shown. A lesson finished since
  /// the last page was read moves the rest down one, so a row already shown
  /// can come again: it is left out.
  Future<void> showMore() async {
    final page = state.value;
    final next = page?.nextPage;
    if (page == null || next == null) return;
    final more = HistoryPage.fromJson(
      await ref
          .read(apiClientProvider)
          .get('$_path/history', query: {'page': '$next'}),
    );
    if (!ref.mounted) return;
    final now = state.value ?? page;
    final shown = {for (final row in now.history) row.id};
    state = AsyncData(
      now.copyWith(
        history: [
          ...now.history,
          ...more.lessons.where((row) => !shown.contains(row.id)),
        ],
        nextPage: () => more.nextPage,
      ),
    );
  }

  /// Saves the note (blank removes it). Throws ApiError when it can't, so
  /// the screen keeps the typed text and says why.
  Future<void> saveNote(String text) async {
    final json = await ref
        .read(apiClientProvider)
        .put('$_path/note', body: {'text': text});
    // The coach may have left the page while it was saving.
    if (!ref.mounted) return;
    final note = json['note'];
    final page = state.value;
    if (page == null) return;
    state = AsyncData(
      page.copyWith(
        note: () =>
            note is Map<String, dynamic> ? StudentNote.fromJson(note) : null,
      ),
    );
  }
}
