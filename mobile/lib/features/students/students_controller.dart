import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import 'students_models.dart';

/// The coach's students, for the Students tab.
final studentsOverviewProvider =
    AsyncNotifierProvider.autoDispose<StudentsController, StudentsOverview>(
      StudentsController.new,
    );

class StudentsController extends AsyncNotifier<StudentsOverview> {
  @override
  Future<StudentsOverview> build() async {
    final json = await ref
        .watch(apiClientProvider)
        .get('/api/v1/coach/students/overview');
    return StudentsOverview.fromJson(json);
  }
}
