import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/models/json_fields.dart';
import '../../core/widgets/radio_row.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import 'group_class_models.dart';

/// "Who can find it?" for a group class: only people with the link, or anyone,
/// with what the choice means under it. On the class form and the class's
/// screen.
class WhoCanFind extends StatelessWidget {
  const WhoCanFind({super.key, required this.listed, required this.onChanged});

  final bool listed;

  /// Null while a change is being sent.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space12,
      children: [
        HcRadioList(
          label: 'Who can find it',
          children: [
            for (final (value, label) in const [
              (false, 'Only people with the link'),
              (true, 'Anyone'),
            ])
              HcRadioRow(
                label: label,
                selected: listed == value,
                onTap: onChanged == null
                    ? null
                    : () {
                        if (listed != value) onChanged(value);
                      },
              ),
          ],
        ),
        Text(
          listed
              ? 'The class is on your booking page, with its price and how '
                    'many places are left. Nobody sees who is in it.'
              : 'The class is not on your booking page.',
          style: HiCoachText.caption.copyWith(color: context.colors.grey),
        ),
      ],
    );
  }
}

/// `GET /api/v1/coach/group_classes/:id/hiding`: the coach's students, and
/// which of them the class is hidden from. Dropped when the sheet closes.
final classHidingProvider = FutureProvider.autoDispose
    .family<List<HidingStudent>, String>(retry: (_, _) => null, (
      ref,
      id,
    ) async {
      final json = await ref
          .watch(apiClientProvider)
          .get('/api/v1/coach/group_classes/$id/hiding');
      return readAnswer(
        () => jsonList(json, 'students', HidingStudent.fromJson),
      );
    });

/// The learner ids a class is to be hidden from, and the ones the coach ticked
/// or unticked.
typedef HideChoice = ({List<String> ids, List<String> changed});

/// "Hide from students". Answers the coach's choice, or null when they go back;
/// the class's screen sends it.
Future<HideChoice?> showHideClassSheet(
  BuildContext context,
  GroupClassDetails details,
) => showLessonSheet<HideChoice>(
  context,
  (_) => _HideClassSheet(details: details),
);

class _HideClassSheet extends ConsumerStatefulWidget {
  const _HideClassSheet({required this.details});

  final GroupClassDetails details;

  @override
  ConsumerState<_HideClassSheet> createState() => _HideClassSheetState();
}

class _HideClassSheetState extends ConsumerState<_HideClassSheet> {
  /// What the coach has ticked or unticked, by learner id.
  final _changed = <String, bool>{};

  bool _hidden(HidingStudent s) => _changed[s.id] ?? s.hidden;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final provider = classHidingProvider(widget.details.id);
    final state = ref.watch(provider);
    final students = state.value;
    final grey = HiCoachText.label.copyWith(color: c.grey);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space16,
          children: [
            const SheetGrabber(),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: HiCoachShape.space16,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        'Hide this class from',
                        style: HiCoachText.title2.copyWith(color: c.ink),
                      ),
                    ),
                    Text(
                      "They won't see it on your booking page, and its link "
                      'tells them it is no longer available. They are not '
                      'told that you hid it. Hiding it from a child hides it '
                      'from their parents too.'
                      '${widget.details.repeatsLine == null ? '' : ' It counts for every week.'}',
                      style: grey,
                    ),
                    if (students != null && students.isEmpty)
                      Text('You have no students yet.', style: grey)
                    else if (students != null)
                      HcRadioList(
                        label: 'Students',
                        children: [
                          for (final s in students)
                            HcRadioRow(
                              label: _label(s),
                              multiple: true,
                              selected: _hidden(s),
                              // Already hidden: it can always be shown again.
                              onTap: s.whyNot != null && !s.hidden
                                  ? null
                                  : () => setState(
                                      () => _changed[s.id] = !_hidden(s),
                                    ),
                            ),
                        ],
                      )
                    else if (state.hasError)
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              state.error is ApiError
                                  ? (state.error! as ApiError).message
                                  : "Couldn't load your students.",
                              style: HiCoachText.label.copyWith(
                                color: c.danger,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => ref.invalidate(provider),
                            child: const Text('Try again'),
                          ),
                        ],
                      )
                    else
                      Center(
                        child: SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: c.emerald700,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: HiCoachShape.space4,
              children: [
                if (students != null && students.isNotEmpty)
                  FilledButton(
                    onPressed: students.every((s) => _hidden(s) == s.hidden)
                        ? null
                        : () => Navigator.of(context).pop<HideChoice>((
                            ids: [
                              for (final s in students)
                                if (_hidden(s)) s.id,
                            ],
                            changed: [
                              for (final s in students)
                                if (_hidden(s) != s.hidden) s.id,
                            ],
                          )),
                    child: const Text('Save'),
                  ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Go back'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// "Chloe, 9 this year · Lisa Moh pays", and why it can't be hidden.
  String _label(HidingStudent s) => [
    s.student.label,
    if (s.student.payerName case final payer?) '$payer pays',
    if (!s.hidden) ?s.whyNot,
  ].join(' · ');
}
