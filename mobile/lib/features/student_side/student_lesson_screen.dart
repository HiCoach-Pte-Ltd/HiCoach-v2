import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/widgets/ink_band.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/status_chip.dart';
import '../places/open_in_maps.dart';
import 'student_models.dart';
import 'student_page.dart';
import 'student_providers.dart';

/// One lesson, for whoever pays for it or is a parent of the child it is for
/// (design/student, Lesson). Its buttons come with piece A4 of the student app
/// plan.
class StudentLessonScreen extends ConsumerWidget {
  const StudentLessonScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final provider = studentLessonProvider(id);
    final state = ref.watch(provider);
    final lesson = state.value;
    return StudentBandPage(
      onRefresh: () => ref.refresh(provider.future),
      band: _Band(lesson),
      children: lesson == null
          ? [
              StudentNotLoaded(
                state: state,
                failed: "Couldn't load this lesson.",
                onRetry: () => ref.invalidate(provider),
              ),
            ]
          : [
              for (final alert in lesson.alerts) _Alert(alert),
              for (final line in lesson.lines)
                Text(line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
              if (lesson.booked)
                Text(
                  changeOnTheWebsite,
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
              HcList(children: [for (final row in lesson.rows) _Fact(row)]),
              if (lesson.notes.isNotEmpty)
                HcList(
                  children: [
                    for (final note in lesson.notes)
                      _Note(label: note.label, text: note.text),
                  ],
                ),
            ],
    );
  }
}

class _Band extends StatelessWidget {
  const _Band(this.lesson);

  final StudentLesson? lesson;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lesson = this.lesson;
    return HcInkBand(
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space12,
        HiCoachShape.space20,
        HiCoachShape.space20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              // The arrow's own space lines it up with the edge.
              Transform.translate(
                offset: const Offset(-HiCoachShape.space12, 0),
                child: IconButton(
                  tooltip: 'Back',
                  onPressed: () => context.canPop()
                      ? context.pop()
                      : context.go(Routes.studentLessons),
                  icon: Icon(Symbols.chevron_left_rounded, color: c.paper),
                ),
              ),
              if (lesson != null)
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: lesson.booked
                        ? HcStatusChip(
                            kind: StatusChipKind.confirmed,
                            label: lesson.status,
                          )
                        : Text(
                            lesson.status,
                            style: HiCoachText.labelStrong.copyWith(
                              color: c.paper,
                            ),
                          ),
                  ),
                ),
            ],
          ),
          if (lesson != null) ...[
            const SizedBox(height: HiCoachShape.space8),
            Semantics(
              header: true,
              child: Text(
                lesson.when,
                style: HiCoachText.title1.copyWith(color: c.paper),
              ),
            ),
            const SizedBox(height: HiCoachShape.space4),
            Text(
              '${lesson.title}\n${lesson.who}',
              style: HiCoachText.bodyText.copyWith(color: c.greyOnDark),
            ),
          ],
        ],
      ),
    );
  }
}

/// A payment that needs the person now. Fixing it here comes with piece A5.
class _Alert extends StatelessWidget {
  const _Alert(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: c.amberSoft,
        border: Border.all(color: c.amber),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Text(
        '$text $fixOnTheWebsite',
        style: HiCoachText.label.copyWith(color: c.amberDeep),
      ),
    );
  }
}

/// A name at the left and what it is at the right; a place opens its map.
class _Fact extends ConsumerWidget {
  const _Fact(this.fact);

  final LessonFact fact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final url = fact.mapsUrl;
    return HcPressable(
      onTap: url == null ? null : () => openInMaps(ref, url),
      builder: (context, pressed) => Semantics(
        container: true,
        button: url != null,
        hint: url == null ? null : 'Opens Google Maps',
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space16,
            vertical: HiCoachShape.space12,
          ),
          color: pressed ? c.emerald50 : c.paper,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: HiCoachShape.space16,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 128),
                child: Text(
                  fact.label,
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
              ),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      if (url != null)
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Padding(
                            padding: const EdgeInsets.only(
                              right: HiCoachShape.space4,
                            ),
                            child: Icon(
                              Symbols.location_on_rounded,
                              size: 16,
                              color: c.emerald700,
                            ),
                          ),
                        ),
                      TextSpan(text: fact.value),
                    ],
                  ),
                  textAlign: TextAlign.end,
                  style: HiCoachText.label.copyWith(
                    color: url == null ? c.ink : c.emerald700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "From Daniel", and what Daniel wrote.
class _Note extends StatelessWidget {
  const _Note({required this.label, required this.text});

  final String label;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return MergeSemantics(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
          horizontal: HiCoachShape.space16,
          vertical: HiCoachShape.space12,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            Text(label, style: HiCoachText.label.copyWith(color: c.grey)),
            Text(text, style: HiCoachText.bodyText.copyWith(color: c.ink)),
          ],
        ),
      ),
    );
  }
}
