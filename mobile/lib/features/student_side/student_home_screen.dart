import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/auth/session_controller.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/ink_band.dart';
import '../notices/notice_bell.dart';
import 'agenda_card.dart';
import 'student_models.dart';
import 'student_page.dart';
import 'student_providers.dart';

/// The student's Home (design/student, Home and Home-new): the next lesson,
/// what waits for an answer, and their coaches.
class StudentHomeScreen extends ConsumerWidget {
  const StudentHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionControllerProvider);
    final state = ref.watch(studentHomeProvider);
    final home = state.value;
    return StudentBandPage(
      tab: 0,
      onRefresh: () => ref.refresh(studentHomeProvider.future),
      band: _Band(
        firstName: session is SignedIn ? session.user.firstName : null,
        home: home,
      ),
      children: home == null
          ? [
              StudentNotLoaded(
                state: state,
                failed: "Couldn't load your lessons.",
                onRetry: () => ref.invalidate(studentHomeProvider),
              ),
            ]
          : home.isNew
          ? [
              if (home.toPay case final toPay?) _ToPay(toPay),
              if (home.findCoach case final find?)
                HcEmptyStateCard(
                  key: const ValueKey('home-find-coach'),
                  title: find.title,
                  text: find.line,
                  actionLabel: find.button,
                  onAction: () => context.push(Routes.studentFind),
                )
              else
                const HcEmptyStateCard(
                  title: 'No lessons yet',
                  text: "Open your coach's link, or ask for one.",
                ),
            ]
          : [
              if (home.toPay case final toPay?) _ToPay(toPay),
              if (home.waitingForYou.isNotEmpty)
                WaitingForYou(home.waitingForYou),
              if (home.waitingForCoach.isNotEmpty)
                AgendaSection(
                  'Waiting for your coach',
                  cards: [
                    for (final card in home.waitingForCoach)
                      AgendaCardView(card, showStatus: false),
                  ],
                ),
              if (home.coaches.isNotEmpty)
                AgendaSection(
                  home.coaches.length == 1 ? 'Your coach' : 'Your coaches',
                  cards: [for (final coach in home.coaches) _Coach(coach)],
                ),
            ],
    );
  }
}

/// "S$80 to pay": why they can't book, and the way to "Your card". Amber, as
/// the box there is.
class _ToPay extends StatelessWidget {
  const _ToPay(this.toPay);

  final ({String title, String line, String button}) toPay;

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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space12,
        children: [
          Semantics(
            header: true,
            child: Text(
              toPay.title,
              style: HiCoachText.title2.copyWith(color: c.amberDeep),
            ),
          ),
          Text(
            toPay.line,
            style: HiCoachText.bodyText.copyWith(color: c.amberDeep),
          ),
          OutlinedButton(
            onPressed: () => context.push(Routes.studentCard),
            style: OutlinedButton.styleFrom(backgroundColor: c.paper),
            child: Text(toPay.button, textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}

class _Band extends StatelessWidget {
  const _Band({required this.firstName, required this.home});

  final String? firstName;
  final StudentHome? home;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final home = this.home;
    final showsLesson = home != null && !home.isNew;
    return HcInkBand(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                // A long name, or large text, puts the day on the next line.
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: HiCoachShape.space12,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        firstName == null ? 'Hi' : 'Hi $firstName',
                        style: HiCoachText.title1.copyWith(color: c.paper),
                      ),
                    ),
                    if (showsLesson)
                      Text(
                        home.today,
                        style: HiCoachText.label.copyWith(color: c.greyOnDark),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: HiCoachShape.space4),
              const NoticeBell(route: Routes.studentNotices),
            ],
          ),
          if (showsLesson) ...[
            const SizedBox(height: HiCoachShape.space16),
            Semantics(
              header: true,
              child: Text(
                'Next lesson',
                style: HiCoachText.labelStrong.copyWith(color: c.greyOnDark),
              ),
            ),
            const SizedBox(height: HiCoachShape.space8),
            if (home.nextLesson case final next?)
              AgendaCardView(next, next: true)
            else
              Text(
                'Nothing booked in the next 4 weeks.',
                style: HiCoachText.bodyText.copyWith(color: c.paper),
              ),
          ],
        ],
      ),
    );
  }
}

/// A coach, with the credit the student has left with them, Book and Message.
/// A coach who can't be booked has their line instead: their chat is closed
/// too.
class _Coach extends StatelessWidget {
  const _Coach(this.coach);

  final StudentCoach coach;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space12,
        children: [
          MergeSemantics(
            child: Row(
              spacing: HiCoachShape.space12,
              children: [
                HcAvatar(name: coach.name, photoUrl: coach.photoUrl, size: 56),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        coach.name,
                        style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                      ),
                      for (final line in coach.creditLines)
                        Text(
                          line,
                          style: HiCoachText.label.copyWith(color: c.grey),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (coach.closedLine case final closed?)
            Text(closed, style: HiCoachText.label.copyWith(color: c.grey))
          else
            LayoutBuilder(
              builder: (context, box) {
                final book = FilledButton(
                  onPressed: () => context.push(Routes.studentBook(coach.slug)),
                  child: Text('Book', semanticsLabel: 'Book ${coach.name}'),
                );
                final message = OutlinedButton(
                  onPressed: () => context.push(Routes.studentChat(coach.slug)),
                  child: Text(
                    'Message',
                    semanticsLabel: 'Message ${coach.name}',
                  ),
                );
                // Side by side, as drawn, while "Message" fits on one line
                // in half the card; one above the other with larger text.
                const gap = HiCoachShape.space8;
                final least = MediaQuery.textScalerOf(context).scale(110);
                if ((box.maxWidth - gap) / 2 < least) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: gap,
                    children: [book, message],
                  );
                }
                return Row(
                  spacing: gap,
                  children: [
                    Expanded(child: book),
                    Expanded(child: message),
                  ],
                );
              },
            ),
          if (coach.packagesLabel case final label?)
            TextButton(
              onPressed: () => context.push(Routes.studentPackages),
              style: TextButton.styleFrom(foregroundColor: c.emerald700),
              child: Text(label, semanticsLabel: '$label, ${coach.name}'),
            ),
          // Under Book and Message, as on hicoach.app's Home; the star is
          // what the rate screen asks for.
          if (coach.review case final review?)
            TextButton.icon(
              onPressed: () => context.push(Routes.studentReview(review.slug)),
              style: TextButton.styleFrom(foregroundColor: c.emerald700),
              icon: const Icon(Symbols.star_rounded, size: 20),
              label: Text(review.label),
            ),
        ],
      ),
    );
  }
}
