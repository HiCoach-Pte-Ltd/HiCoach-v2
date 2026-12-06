import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import 'lesson_details.dart';

/// One lesson of the coach, as the lesson details screen shows it. Dropped when
/// the screen is left, so every visit starts from the API. Reload with
/// `ref.invalidate(lessonDetailsProvider(id))`.
final lessonDetailsProvider = FutureProvider.autoDispose
    .family<LessonDetails, String>((ref, id) async {
      final json = await ref
          .watch(apiClientProvider)
          .get('/api/v1/coach/lessons/$id');
      return LessonDetails.fromJson(json);
    });
