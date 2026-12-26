import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/shows_answer.dart';
import '../../core/models/json_fields.dart';
import '../home/home_controller.dart';
import '../lesson/disagreement.dart' show DisagreedAbout;
import '../schedule/schedule_controller.dart';
import 'class_no_show.dart';
import 'group_class_models.dart';
import 'late_cancel.dart';

/// One group class of the coach, as its screen shows it. Dropped when the
/// screen is left, so every visit starts from the API. Reload with
/// `ref.invalidate(groupClassProvider(id))`.
final groupClassProvider = AsyncNotifierProvider.autoDispose
    .family<GroupClassController, GroupClassDetails, String>(
      GroupClassController.new,
    );

class GroupClassController extends AsyncNotifier<GroupClassDetails>
    with ShowsAnswer<GroupClassDetails> {
  GroupClassController(this.id);

  final String id;

  @override
  Future<GroupClassDetails> build() async {
    final json = await ref
        .watch(apiClientProvider)
        .get('/api/v1/coach/group_classes/$id');
    return GroupClassDetails.fromJson(json);
  }

  /// Cancels the class: [scope] is one of its `cancelChoices` ("this_class",
  /// or "all_later" for a week of a weekly class), [reason] one of that
  /// choice's reasons (none when nobody is in the classes) and [detail] one of
  /// that reason's whys, or null, and [shown] what the reason came with. The
  /// screen then shows the class as cancelled; answers the API's sentence
  /// saying who was told and any penalty point ("Class cancelled. Marcus Tan
  /// has been told.").
  Future<String> cancel(
    String scope, {
    String? reason,
    String? detail,
    String? shown,
  }) async {
    final json = await ref
        .read(apiClientProvider)
        .post(
          '/api/v1/coach/group_classes/$id/cancel',
          body: {
            'scope': scope,
            'reason': ?reason,
            'detail': ?detail,
            'shown': ?shown,
          },
        );
    final said = jsonString(json, 'said');
    show(json);
    return said;
  }

  /// Says whether a student who cancelled late still counts towards the class
  /// size, which sets what the others pay.
  Future<void> answerLateCancel(
    LateCancel cancel, {
    required bool counts,
  }) async {
    final json = await sendLateCancelChoice(
      ref.read(apiClientProvider),
      classId: id,
      cancel: cancel,
      counts: counts,
    );
    show(json);
  }

  /// Agrees that the coach didn't show up for the student whose place it is,
  /// or says they were there. For a weather [report], agrees that it stops the
  /// class, or says no.
  Future<void> answerNoShow(ClassNoShow report, {required bool agree}) async {
    final json = await sendClassNoShowAnswer(
      ref.read(apiClientProvider),
      report.kind,
      classId: id,
      placeId: report.id,
      agree: agree,
    );
    show(json);
  }

  /// Lets anyone find the class, or only people with the link. For a weekly
  /// class it counts for every week.
  Future<void> list({required bool listed}) async {
    final json = await ref
        .read(apiClientProvider)
        .patch('/api/v1/coach/group_classes/$id', body: {'listed': listed});
    show(json);
  }

  /// Changes what the class is called and what it covers. [scope] is one of its
  /// `editChoices`; an empty text clears it, and null leaves it as it is.
  Future<void> editWords({
    required String scope,
    String? title,
    String? description,
  }) async {
    final json = await ref
        .read(apiClientProvider)
        .patch(
          '/api/v1/coach/group_classes/$id/words',
          body: {'scope': scope, 'title': ?title, 'description': ?description},
        );
    show(json);
  }

  /// Gives a weekly class another price or place ([terms], as the API takes
  /// them); everyone who comes is told.
  Future<void> changeTerms(Map<String, dynamic> terms) async {
    final json = await ref
        .read(apiClientProvider)
        .patch('/api/v1/coach/group_classes/$id/terms', body: terms);
    show(json);
  }

  /// Hides the class from these students (learner ids) and nobody else. Only
  /// the ones in [changed] are changed: the others may be newer on the server.
  Future<void> hideFrom(
    List<String> learnerIds, {
    required List<String> changed,
  }) async {
    final json = await ref
        .read(apiClientProvider)
        .put(
          '/api/v1/coach/group_classes/$id/hiding',
          body: {'learner_ids': learnerIds, 'changed': changed},
        );
    show(json);
  }

  /// Weather stopped the class at [stoppedAt], one of the times its sheet
  /// offers, as the API takes it.
  Future<void> reportWeather(String stoppedAt) async {
    final json = await ref
        .read(apiClientProvider)
        .post(
          '/api/v1/coach/group_classes/$id/weather_report',
          body: {'stopped_at': stoppedAt},
        );
    show(json);
  }

  /// Shows the class as the API answered it, also what was written about a
  /// student's place ([classDisagreedAbout]). Schedule and Home are read
  /// again: a cancelled class leaves them, and what it earns changes.
  void show(Map<String, dynamic> json) {
    showAnswer(GroupClassDetails.fromJson(json));
    ref
      ..invalidate(scheduleProvider)
      ..invalidate(requestsProvider)
      ..invalidate(homeControllerProvider);
  }
}

/// What the coach disagrees about when it is one student's place in class
/// [classId]: its words and files go to the place's own address, and the class
/// shows the answer.
DisagreedAbout classDisagreedAbout(String classId, String placeId) =>
    DisagreedAbout(
      path: '/api/v1/coach/group_classes/$classId/disagreements/$placeId',
      show: (container, answer) =>
          container.read(groupClassProvider(classId).notifier).show(answer),
    );
