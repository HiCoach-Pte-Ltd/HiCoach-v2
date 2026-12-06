import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/api_error.dart';
import '../../core/models/json_fields.dart';

/// The answer of `GET /api/v1/coach/lessons/:id/cancellation_preview`: what
/// cancelling would do, in the API's own sentences.
class CancellationPreview {
  const CancellationPreview({
    required this.reason,
    required this.scope,
    required this.lessonsCount,
    required this.outcome,
  });

  final String reason;
  final String scope;

  /// How many lessons would be cancelled.
  final int lessonsCount;

  /// The "What happens" sentences, shown as given.
  final List<String> outcome;

  factory CancellationPreview.fromJson(Map<String, dynamic> json) =>
      CancellationPreview(
        reason: jsonString(json, 'reason'),
        scope: jsonString(json, 'scope'),
        lessonsCount: jsonInt(json, 'lessons_count'),
        outcome: jsonStrings(json, 'outcome'),
      );
}

/// Which preview: a lesson, a reason (`weather`, `student_asked`, `other`) and
/// a scope (`this_lesson`, `all_later`).
typedef CancellationPreviewKey = ({String id, String reason, String scope});

/// The preview for one reason; dropped when the sheet closes.
/// A failure is shown with "Try again", not retried behind the coach's back.
final cancellationPreviewProvider = FutureProvider.autoDispose
    .family<CancellationPreview, CancellationPreviewKey>(
      retry: (_, _) => null,
      (ref, key) async {
        final json = await ref
            .watch(apiClientProvider)
            .get(
              '/api/v1/coach/lessons/${key.id}/cancellation_preview',
              query: {'reason': key.reason, 'scope': key.scope},
            );
        try {
          return CancellationPreview.fromJson(json);
        } on FormatException {
          throw const ApiError(
            'unexpected_response',
            'The server sent something the app does not understand.',
            200,
          );
        }
      },
    );
