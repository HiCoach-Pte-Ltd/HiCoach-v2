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
import '../../core/widgets/avatar.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/tab_bar.dart';
import '../chat/chat_controller.dart' show openChat;
import 'students_controller.dart';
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
    final wide = HcLayout.wideOf(context);

    final List<Widget> children;
    if (overview != null) {
      children = _list(context, overview);
    } else if (state.hasError && !signedOut) {
      children = [
        const SizedBox(height: HiCoachShape.space40),
        Text(
          "Couldn't load your students.",
          textAlign: TextAlign.center,
          style: HiCoachText.bodyStrong.copyWith(color: c.ink),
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
        Center(child: CircularProgressIndicator(color: c.emerald500)),
      ];
    }

    return Scaffold(
      backgroundColor: c.paper2,
      body: SafeArea(
        bottom: false,
        child: Align(
          // On a computer the list keeps a phone's width beside the menu.
          alignment: wide ? Alignment.topLeft : Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: wide ? 440 + 2 * HiCoachShape.space32 : double.infinity,
            ),
            child: RefreshIndicator(
              color: c.emerald700,
              backgroundColor: c.paper,
              onRefresh: () => ref.refresh(studentsOverviewProvider.future),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  wide ? HiCoachShape.space32 : HiCoachShape.space16,
                  wide ? HiCoachShape.space32 : HiCoachShape.space20,
                  wide ? HiCoachShape.space32 : HiCoachShape.space16,
                  HiCoachShape.space24,
                ),
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Students',
                      style: HiCoachText.title1.copyWith(color: c.ink),
                    ),
                  ),
                  if (overview != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      overview.countLine,
                      style: HiCoachText.label.copyWith(color: c.grey),
                    ),
                  ],
                  ...children,
                ],
              ),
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
    if (overview.students.isEmpty) return [const _NoStudents()];
    final shown = overview.students.where((s) => s.matches(_query)).toList();
    return [
      const SizedBox(height: HiCoachShape.space16),
      TextField(
        controller: _search,
        onChanged: (v) => setState(() => _query = v),
        textInputAction: TextInputAction.search,
        decoration: const InputDecoration(
          hintText: 'Search by name',
          prefixIcon: Icon(Symbols.search_rounded),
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
            'No student called “${_query.trim()}”.',
            style: HiCoachText.label.copyWith(color: c.grey),
          ),
        ),
      for (final s in shown)
        Padding(
          padding: const EdgeInsets.only(bottom: HiCoachShape.space12),
          child: _StudentCard(
            key: ValueKey('student-${s.learnerId}'),
            student: s,
            packagesOnOffer: overview.packagesOnOffer,
          ),
        ),
    ];
  }
}

/// One student: who they are and who pays, the figures, the credit left and
/// the three buttons. Tapping the card itself does nothing for now.
class _StudentCard extends ConsumerStatefulWidget {
  const _StudentCard({
    super.key,
    required this.student,
    required this.packagesOnOffer,
  });

  final StudentRow student;
  final bool packagesOnOffer;

  @override
  ConsumerState<_StudentCard> createState() => _StudentCardState();
}

class _StudentCardState extends ConsumerState<_StudentCard> {
  bool _opening = false;

  Future<void> _message() async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final id = await openChat(
        ref.read(apiClientProvider),
        personId: widget.student.payerId,
      );
      if (mounted) await context.push(Routes.chat(id));
    } on ApiError catch (e) {
      _say(e.message);
    } on FormatException {
      _say('The server sent something the app does not understand.');
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  /// Sends the payer a package; with none on offer, opens Packages, and
  /// reads the list again on the way back in case one was added.
  Future<void> _package() async {
    final s = widget.student;
    if (widget.packagesOnOffer) {
      await context.push(Routes.packageSendTo(s.learnerId, s.payerId));
      return;
    }
    await context.push(Routes.settingsPackages);
    ref.invalidate(studentsOverviewProvider);
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = widget.student;
    final sub = [?s.learnerAge, ?s.payerLine];
    final subLine = s.payerLine == null ? null : sub.join(' · ');
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              HcAvatar(name: s.name, photoUrl: null),
              const SizedBox(width: HiCoachShape.space12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.name,
                      style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                    ),
                    if (subLine != null)
                      Text(
                        subLine,
                        style: HiCoachText.label.copyWith(color: c.grey),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: HiCoachShape.space12),
          if (s.lessonsTaught > 0)
            Wrap(
              spacing: HiCoachShape.space16,
              runSpacing: HiCoachShape.space4,
              children: [
                _Figure(
                  value: '${s.lessonsTaught}',
                  caption: s.lessonsTaught == 1 ? 'lesson' : 'lessons',
                ),
                if (s.earned case final earned?)
                  _Figure(value: earned, caption: 'earned'),
                if (s.lastLesson case final last?)
                  _Figure(value: last, caption: 'last lesson'),
              ],
            )
          else
            Text.rich(
              TextSpan(
                text: 'No lessons yet',
                children: [
                  if (s.nextLesson case final next?) ...[
                    const TextSpan(text: ' · Next lesson '),
                    TextSpan(
                      text: next,
                      style: TextStyle(
                        color: c.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
              style: HiCoachText.label.copyWith(color: c.grey),
            ),
          for (final credit in s.credit) _Credit(credit: credit),
          const SizedBox(height: HiCoachShape.space16),
          // One height for all three, the tallest one's when large text
          // wraps a word.
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: HiCoachShape.space8,
              children: [
                _Action(
                  icon: Symbols.chat_bubble_rounded,
                  label: 'Message',
                  semanticsLabel: 'Message ${s.payerFirstName}',
                  onTap: _message,
                ),
                _Action(
                  icon: Symbols.add_rounded,
                  label: 'New lesson',
                  semanticsLabel: 'New lesson for ${s.name}',
                  onTap: () => context.push(
                    Routes.lessonLinkFor(s.learnerId, s.payerId),
                  ),
                ),
                _Action(
                  icon: Symbols.send_rounded,
                  label: 'Package',
                  semanticsLabel: 'Send ${s.payerFirstName} a package',
                  onTap: _package,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A figure in Sora with its caption under it: "14" / "lessons".
class _Figure extends StatelessWidget {
  const _Figure({required this.value, required this.caption});

  final String value;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: HiCoachText.price.copyWith(color: c.ink)),
        Text(caption, style: HiCoachText.caption.copyWith(color: c.grey)),
      ],
    );
  }
}

/// One payer's credit for one sport: the package bar when it came from a
/// package, then the line.
class _Credit extends StatelessWidget {
  const _Credit({required this.credit});

  final StudentCredit credit;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final used = credit.packageUsed;
    return Padding(
      padding: const EdgeInsets.only(top: HiCoachShape.space12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (used != null)
            Padding(
              padding: const EdgeInsets.only(bottom: HiCoachShape.space8),
              child: Semantics(
                label: 'Package used',
                value: '${(used * 100).round()}%',
                child: ClipRRect(
                  key: const ValueKey('package-bar'),
                  borderRadius: BorderRadius.circular(HiCoachShape.radiusSm),
                  child: LinearProgressIndicator(
                    value: used,
                    minHeight: 6,
                    backgroundColor: c.paper2,
                    color: c.emerald500,
                  ),
                ),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  Symbols.confirmation_number_rounded,
                  size: 18,
                  fill: 1,
                  color: c.emerald700,
                ),
              ),
              const SizedBox(width: HiCoachShape.space8),
              Expanded(
                child: Text(
                  credit.line,
                  style: HiCoachText.label.copyWith(color: c.ink),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One of the card's three equal buttons: an icon above a short word. Screen
/// readers hear the whole action ("Message Lisa").
class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.semanticsLabel,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String semanticsLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Expanded(
      child: Semantics(
        button: true,
        label: semanticsLabel,
        excludeSemantics: true,
        onTap: onTap,
        child: HcPressable(
          onTap: onTap,
          builder: (context, pressed) => Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(
              horizontal: HiCoachShape.space4,
              vertical: HiCoachShape.space8,
            ),
            decoration: BoxDecoration(
              color: pressed ? c.emerald50 : c.paper2,
              borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 2,
              children: [
                Icon(icon, size: 18, fill: 1, color: c.ink),
                Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: HiCoachText.labelStrong.copyWith(
                    color: c.ink,
                    fontSize: 13,
                    height: 16 / 13,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// No students yet: what fills the list, and the two ways to get some.
class _NoStudents extends StatelessWidget {
  const _NoStudents();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      margin: const EdgeInsets.only(top: HiCoachShape.space16),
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
          Wrap(
            spacing: HiCoachShape.space8,
            runSpacing: HiCoachShape.space8,
            children: [
              FilledButton.icon(
                onPressed: () =>
                    context.push(Routes.lessonLinkFrom(HcTabBar.studentsIndex)),
                icon: const Icon(Symbols.add_rounded, size: 18),
                label: const Text('New lesson'),
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    context.push(Routes.inviteFrom(HcTabBar.studentsIndex)),
                icon: const Icon(Symbols.person_add_rounded, size: 18),
                label: const Text('Invite students'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
