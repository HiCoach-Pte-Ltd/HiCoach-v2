import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/page_list.dart';
import '../../core/widgets/tab_bar.dart';
import '../../core/widgets/told.dart';
import '../links/link_models.dart' show noStudentFound;
import 'students_controller.dart';
import 'student_card.dart';
import 'students_models.dart';

/// The Students tab (docs/superpowers/specs/2026-12-09-students-tab-design.md):
/// every student the coach has, one card each, with lessons taught, what the
/// coach earned from them, their last lesson and the credit left, and three
/// buttons: Message, New lesson and Package. The figures come from the API.
class StudentsScreen extends ConsumerStatefulWidget {
  const StudentsScreen({super.key});

  @override
  ConsumerState<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends ConsumerState<StudentsScreen> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(studentsOverviewProvider);
    final overview = state.value;
    final signedOut =
        state.error is ApiError && (state.error! as ApiError).status == 401;

    final List<Widget> children;
    if (overview != null) {
      children = _list(context, overview);
    } else if (state.hasError && !signedOut) {
      children = [
        const SizedBox(height: HiCoachShape.space40),
        HcTold(
          child: Text(
            "Couldn't load your students.",
            textAlign: TextAlign.center,
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
        ),
        const SizedBox(height: HiCoachShape.space16),
        Center(
          child: OutlinedButton(
            onPressed: () => ref.invalidate(studentsOverviewProvider),
            child: const Text('Try again'),
          ),
        ),
      ];
    } else {
      children = [
        const SizedBox(height: HiCoachShape.space40),
        Center(child: CircularProgressIndicator(color: c.emerald700)),
      ];
    }

    return Scaffold(
      backgroundColor: c.paper2,
      body: SafeArea(
        top: false,
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            // On a computer the list is one column in the middle, as every
            // page that is one column.
            constraints: BoxConstraints(
              maxWidth: HcLayout.wideOf(context)
                  ? wideReadingWidth
                  : double.infinity,
            ),
            child: Column(
              children: [
                HcTabBand(title: 'Students', about: overview?.countLine),
                Expanded(
                  child: RefreshIndicator(
                    color: c.emerald700,
                    backgroundColor: c.paper,
                    onRefresh: () =>
                        ref.refresh(studentsOverviewProvider.future),
                    child: HcPageList(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(
                        HiCoachShape.space20,
                        HiCoachShape.space20,
                        HiCoachShape.space20,
                        HiCoachShape.space24,
                      ),
                      children: children,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: HcTabBar(
        currentIndex: HcTabBar.studentsIndex,
        requestsWaiting: ref.watch(requestsWaitingProvider),
        unreadMessages: ref.watch(unreadMessagesProvider),
        onSelected: (i) => context.go(Routes.forTab(i)),
      ),
    );
  }

  List<Widget> _list(BuildContext context, StudentsOverview overview) {
    final c = context.colors;
    final invited = switch (overview.invitedLine) {
      final line? => HcList(
        children: [
          HcListRow(
            icon: Symbols.person_add_rounded,
            title: 'Invited, not joined yet',
            sub: line,
            onTap: () =>
                context.push(Routes.inviteFrom(HcTabBar.studentsIndex)),
          ),
        ],
      ),
      _ => null,
    };
    if (overview.students.isEmpty) {
      return [
        const _NoStudents(),
        if (invited != null) ...[
          const SizedBox(height: HiCoachShape.space16),
          invited,
        ],
      ];
    }
    final shown = overview.students.where((s) => s.matches(_query)).toList();
    return [
      // The box's name for a screen reader once something is typed: the
      // example text, read until then, is gone.
      Semantics(
        label: _query.isEmpty ? null : 'Search by name',
        child: TextField(
          controller: _search,
          onChanged: (v) => setState(() => _query = v),
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'Search by name',
            // Whole with large text, on a second line.
            hintMaxLines: 2,
            prefixIcon: Icon(Symbols.search_rounded),
          ),
        ),
      ),
      const SizedBox(height: HiCoachShape.space16),
      if (shown.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 2,
            vertical: HiCoachShape.space8,
          ),
          child: Text(
            noStudentFound,
            style: HiCoachText.label.copyWith(color: c.grey),
          ),
        ),
      for (final s in shown)
        Padding(
          padding: const EdgeInsets.only(bottom: HiCoachShape.space12),
          child: StudentCard(
            key: ValueKey('student-${s.learnerId}'),
            student: s,
            packagesOnOffer: overview.packagesOnOffer,
            onOpen: () => context.push(Routes.student(s.learnerId)),
          ),
        ),
      if (_query.trim().isEmpty) ?invited,
    ];
  }
}

/// No students yet: what fills the list, and the two ways to get some.
class _NoStudents extends StatelessWidget {
  const _NoStudents();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space24,
        HiCoachShape.space20,
        HiCoachShape.space24,
      ),
      decoration: BoxDecoration(
        color: c.emerald50,
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your students show here once they book or confirm a lesson.',
            style: HiCoachText.bodyText.copyWith(color: c.emerald800),
          ),
          const SizedBox(height: HiCoachShape.space16),
          const FirstStudentButtons(tabIndex: HcTabBar.studentsIndex),
        ],
      ),
    );
  }
}

/// The two ways to get a first student. [tabIndex] is the tab both lead back to.
class FirstStudentButtons extends StatelessWidget {
  const FirstStudentButtons({super.key, required this.tabIndex});

  final int tabIndex;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: HiCoachShape.space8,
    runSpacing: HiCoachShape.space8,
    children: [
      FilledButton.icon(
        onPressed: () => context.push(Routes.lessonLinkFrom(tabIndex)),
        icon: const Icon(Symbols.add_rounded, size: 18),
        label: const Text('New lesson'),
      ),
      OutlinedButton.icon(
        onPressed: () => context.push(Routes.inviteFrom(tabIndex)),
        icon: const Icon(Symbols.person_add_rounded, size: 18),
        label: const Text('Invite students'),
      ),
    ],
  );
}
