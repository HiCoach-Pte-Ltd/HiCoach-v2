import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/models/lesson_card.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/pressable.dart';
import '../lesson/series_scope_sheet.dart';

/// "Ask Marcus about the court" (spec, "Weather on the lesson card"): opens
/// the chat with the lesson's student with the question as a draft. Nothing
/// is sent until the coach sends it, and they can change it first.
void askAboutRain(BuildContext context, LessonCard lesson) {
  final ask = lesson.rain?.check?.ask;
  if (ask == null) return;
  context.push(Routes.chatFromLesson(lesson.id), extra: ask.message);
}

/// The credit NEA's data requires wherever it shows (spec, "Weather on the
/// lesson card", "Credits"): a small line under the lessons that opens the
/// full credit.
class RainCredit extends StatelessWidget {
  const RainCredit({super.key});

  static const label = 'Weather data: NEA';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    void open() => showLessonSheet<void>(context, (_) => const _CreditSheet());
    return Align(
      alignment: Alignment.centerLeft,
      child: HcTapSemantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: open,
        child: HcPressable(
          onTap: open,
          builder: (context, pressed) => ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    label,
                    style: HiCoachText.caption.copyWith(
                      color: pressed ? c.ink : c.grey,
                      decoration: TextDecoration.underline,
                    ),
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

/// Where the forecast and the rain check come from, in the words the
/// Singapore Open Data Licence asks for, with its link. It names NEA as the
/// source and nothing more, so it can't read as NEA endorsing HiCoach.
class _CreditSheet extends ConsumerWidget {
  const _CreditSheet();

  static const notice =
      "Contains information from the National Environment Agency's 2-hour "
      'weather forecast, 24-hour weather forecast and rainfall datasets, '
      'accessed from data.gov.sg, which is made available under the terms of '
      'the Singapore Open Data Licence version 1.0.';
  static final _licence = Uri.parse('https://data.gov.sg/open-data-licence');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final body = HiCoachText.bodyText.copyWith(color: c.ink);
    final caption = HiCoachText.caption.copyWith(color: c.grey);
    void open(Uri uri) => ref.read(sharingProvider).open(uri);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetGrabber(),
            Semantics(
              header: true,
              child: Text(
                'Weather data',
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            const SizedBox(height: HiCoachShape.space16),
            Text('The forecast and the rain check', style: caption),
            const SizedBox(height: HiCoachShape.space4),
            Text(notice, style: body),
            _CreditLink(
              label: 'Singapore Open Data Licence',
              onTap: () => open(_licence),
            ),
            const SizedBox(height: HiCoachShape.space16),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreditLink extends StatelessWidget {
  const _CreditLink({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Align(
      alignment: Alignment.centerLeft,
      child: HcTapSemantics(
        link: true,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: HcPressable(
          onTap: onTap,
          builder: (context, pressed) => ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Symbols.open_in_new_rounded,
                  size: 16,
                  color: c.emerald700,
                ),
                const SizedBox(width: HiCoachShape.space8),
                Flexible(
                  child: Text(
                    label,
                    style: HiCoachText.bodyStrong.copyWith(
                      color: pressed ? c.emerald800 : c.emerald700,
                    ),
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
