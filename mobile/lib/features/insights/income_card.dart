import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/models/json_fields.dart';
import '../../core/widgets/focus_ring.dart';
import '../../core/widgets/label_and_value.dart';
import '../../core/sharing/sharing.dart';
import 'earnings_screen.dart';

/// The answer of `GET /api/v1/coach/income_statement` (docs/api/README.md).
class IncomeStatement {
  const IncomeStatement({
    required this.year,
    required this.years,
    required this.title,
    required this.paid,
    required this.fee,
    required this.received,
    required this.note,
  });

  final String year;

  /// The years that can be picked, the newest first.
  final List<String> years;

  /// "Income statement 2026".
  final String title;
  final String paid;
  final String fee;
  final String received;
  final String note;

  factory IncomeStatement.fromJson(Map<String, dynamic> json) {
    try {
      return IncomeStatement(
        year: json['year']! as String,
        years: (json['years']! as List).cast<String>().toList(),
        title: json['title']! as String,
        paid: json['paid']! as String,
        fee: json['fee']! as String,
        received: json['received']! as String,
        note: json['note']! as String,
      );
    } on TypeError catch (e) {
      throw FormatException('coach_income_statement: $e');
    }
  }
}

/// One year's statement (null is this year).
final incomeStatementProvider = FutureProvider.autoDispose
    .family<IncomeStatement, String?>(retry: (_, _) => null, (ref, year) async {
      final json = await ref
          .watch(apiClientProvider)
          .get('/api/v1/coach/income_statement', query: {'year': ?year});
      return readAnswer(() => IncomeStatement.fromJson(json));
    });

/// "Income statement" (docs/requirements.md, "Yearly income statement"): a
/// year's totals, and the months as a PDF or a spreadsheet for the coach's
/// tax filing.
class IncomeCard extends ConsumerStatefulWidget {
  const IncomeCard({super.key});

  @override
  ConsumerState<IncomeCard> createState() => _IncomeCardState();
}

class _IncomeCardState extends ConsumerState<IncomeCard> {
  String? _year;

  /// The last one shown, kept while another year loads.
  IncomeStatement? _shown;

  /// `pdf` or `csv` while it is being fetched.
  String? _saving;

  Future<void> _save(
    BuildContext button,
    IncomeStatement statement,
    String kind,
  ) async {
    if (_saving != null) return;
    setState(() => _saving = kind);
    final box = button.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    try {
      final bytes = await ref
          .read(apiClientProvider)
          .download(
            '/api/v1/coach/income_statement/file',
            query: {'year': statement.year, 'kind': kind},
          );
      await ref
          .read(sharingProvider)
          .saveFile(
            bytes,
            name: 'HiCoach income statement ${statement.year}.$kind',
            type: kind == 'pdf' ? 'application/pdf' : 'text/csv',
            origin: origin,
          );
    } on ApiError catch (e) {
      _say(e.message);
    } on Exception {
      _say("Couldn't save the file. Try again.");
    } finally {
      if (mounted) setState(() => _saving = null);
    }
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
    final provider = incomeStatementProvider(_year);
    final state = ref.watch(provider);
    if (state.value != null) _shown = state.value;
    final statement = state.value ?? _shown;
    final grey = HiCoachText.label.copyWith(color: c.grey);
    if (state.hasError && !state.isLoading) {
      final error = state.error;
      return EarningsCard(
        title: 'Income statement',
        children: [
          const SizedBox(height: HiCoachShape.space4),
          Text(
            error is ApiError
                ? error.message
                : "Couldn't load your income statement.",
            style: grey,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: () => ref.invalidate(provider),
              child: const Text('Try again'),
            ),
          ),
        ],
      );
    }
    if (statement == null) {
      return EarningsCard(
        title: 'Income statement',
        children: [
          Padding(
            padding: const EdgeInsets.all(HiCoachShape.space16),
            child: Center(
              child: CircularProgressIndicator(color: c.emerald700),
            ),
          ),
        ],
      );
    }
    Widget row(String label, String amount, {bool total = false}) => Padding(
      padding: const EdgeInsets.only(top: HiCoachShape.space8),
      child: MergeSemantics(
        child: HcLabelAndValue(
          label: Text(
            label,
            style: (total ? HiCoachText.labelStrong : HiCoachText.label)
                .copyWith(color: c.ink),
          ),
          value: EarningsNumber(amount, color: total ? c.emerald800 : null),
        ),
      ),
    );
    Widget file(String kind, String label, IconData icon) => Builder(
      builder: (button) => OutlinedButton.icon(
        key: ValueKey('income-$kind'),
        onPressed: state.isLoading || _saving != null
            ? null
            : () => _save(button, statement, kind),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: HiCoachShape.space8),
          minimumSize: const Size(0, 44),
          textStyle: HiCoachText.labelStrong,
        ),
        icon: Icon(icon, size: 20),
        // One word, kept whole on a small phone.
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            _saving == kind ? 'Saving' : label,
            semanticsLabel: 'Save ${statement.title} as $label',
            softWrap: false,
          ),
        ),
      ),
    );
    final files = [
      file('pdf', 'PDF', Symbols.description_rounded),
      file('csv', 'Spreadsheet', Symbols.table_rounded),
    ];
    return EarningsCard(
      title: 'Income statement',
      trailing: _YearPicker(
        year: statement.year,
        years: statement.years,
        onPick: (year) => setState(() => _year = year),
      ),
      children: [
        AnimatedOpacity(
          opacity: state.isLoading ? 0.5 : 1,
          duration: const Duration(milliseconds: 150),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: HiCoachShape.space4),
              row('Students paid', statement.paid),
              row("HiCoach's fee", statement.fee),
              const SizedBox(height: HiCoachShape.space8),
              Divider(color: c.line),
              row('You received', statement.received, total: true),
            ],
          ),
        ),
        const SizedBox(height: HiCoachShape.space16),
        // With large text one goes under the other.
        if (MediaQuery.textScalerOf(context).scale(1) > 1.2)
          ...files.expand(
            (f) => [f, const SizedBox(height: HiCoachShape.space8)],
          )
        else
          Row(
            spacing: HiCoachShape.space8,
            children: [for (final f in files) Expanded(child: f)],
          ),
        const SizedBox(height: HiCoachShape.space8),
        Text(statement.note, style: grey),
      ],
    );
  }
}

class _YearPicker extends StatelessWidget {
  const _YearPicker({
    required this.year,
    required this.years,
    required this.onPick,
  });

  final String year;
  final List<String> years;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final name = Text(
      year,
      style: HiCoachText.labelStrong.copyWith(color: c.ink),
    );
    if (years.length < 2) return name;
    return HcFocusRing(
      radius: BorderRadius.circular(HiCoachShape.radiusMd),
      child: PopupMenuButton<String>(
        key: const ValueKey('income-year'),
        tooltip: 'Choose a year',
        position: PopupMenuPosition.under,
        color: c.paper,
        surfaceTintColor: c.paper,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: c.line),
          borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
        ),
        onSelected: onPick,
        itemBuilder: (_) => [
          for (final y in years)
            PopupMenuItem(
              value: y,
              child: Semantics(
                selected: y == year,
                child: Text(y, style: HiCoachText.label.copyWith(color: c.ink)),
              ),
            ),
        ],
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: HiCoachShape.space12),
          decoration: BoxDecoration(
            border: Border.all(color: c.line),
            borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: HiCoachShape.space4,
            children: [
              name,
              ExcludeSemantics(
                child: Icon(
                  Symbols.keyboard_arrow_down_rounded,
                  size: 18,
                  color: c.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
