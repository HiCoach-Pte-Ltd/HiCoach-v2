import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import 'agenda_card.dart' show AgendaSection;
import 'payments_models.dart';
import 'student_lesson_screen.dart' show StudentPageBand;
import 'student_page.dart';
import 'student_providers.dart';

/// "Payments" (spec, "Payments page"), from Account: hicoach.app's
/// /account/payments, one year at a time, in the server's words.
class StudentPaymentsScreen extends ConsumerStatefulWidget {
  const StudentPaymentsScreen({super.key});

  @override
  ConsumerState<StudentPaymentsScreen> createState() =>
      _StudentPaymentsScreenState();
}

class _StudentPaymentsScreenState extends ConsumerState<StudentPaymentsScreen> {
  int? _year;

  @override
  Widget build(BuildContext context) {
    final provider = studentPaymentsProvider(_year);
    final state = ref.watch(provider);
    final page = state.value;
    final hint = HiCoachText.label.copyWith(color: context.colors.grey);
    return StudentBandPage(
      // A year opened from the bottom of another starts at its top.
      key: ValueKey(_year),
      onRefresh: () => ref.refresh(provider.future),
      band: StudentPageBand(
        when: page?.title ?? 'Payments',
        about: page?.payerLine,
        back: Routes.studentAccount,
      ),
      children: page == null
          ? [
              StudentNotLoaded(
                state: state,
                failed: "Couldn't load your payments.",
                onRetry: () => ref.invalidate(provider),
              ),
            ]
          : [
              if (page.noneLine case final none?)
                HcEmptyStateCard(title: 'No payments yet', text: none)
              else
                Text(page.hint, style: hint),
              if (page.oldAppLine case final line?) Text(line, style: hint),
              for (final month in page.months)
                AgendaSection(
                  month.name,
                  cards: [
                    Text(
                      month.totalLine,
                      style: HiCoachText.price.copyWith(
                        color: context.colors.ink,
                      ),
                    ),
                    if (month.namesLine case final names?)
                      Text(names, style: hint),
                    if (month.waysLine case final ways?)
                      Text(ways, style: hint),
                    HcList(
                      children: [for (final p in month.payments) _Paid(p)],
                    ),
                  ],
                ),
              if (page.printLine case final line?) Text(line, style: hint),
              for (final year in page.otherYears)
                OutlinedButton(
                  onPressed: () => setState(() => _year = year),
                  child: Text('Payments in $year'),
                ),
            ],
    );
  }
}

/// One payment, with its amount at the right, or under it with large text.
class _Paid extends StatelessWidget {
  const _Paid(this.payment);

  final PaidRow payment;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final label = HiCoachText.label.copyWith(color: c.ink);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Text(payment.day, style: HiCoachText.startTime.copyWith(color: c.ink)),
        Text(payment.title, style: label),
        for (final line in [?payment.who, ...payment.lines])
          Text(SgFormat.wholeTimes(line), style: label.copyWith(color: c.grey)),
      ],
    );
    final amount = Text(payment.amount, style: label);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: HiCoachShape.space16,
          vertical: HiCoachShape.space12,
        ),
        child: HcLayout.largeTextOf(context)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [words, amount],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: HiCoachShape.space12,
                children: [
                  Expanded(child: words),
                  amount,
                ],
              ),
      ),
    );
  }
}
