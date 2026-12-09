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

/// The credit both weather sources require wherever their data shows (spec,
/// "Weather on the lesson card", "Credits"): a small line under the lessons
/// that opens the full credits.
class RainCredit extends StatelessWidget {
  const RainCredit({super.key});

  static const label = 'Weather data: OpenWeather and NEA';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Align(
      alignment: Alignment.centerLeft,
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: HcPressable(
          onTap: () =>
              showLessonSheet<void>(context, (_) => const _CreditSheet()),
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

/// Where the forecast and the rain check come from, in the words each source
/// asks for, with its link.
class _CreditSheet extends ConsumerWidget {
  const _CreditSheet();

  static final _openWeather = Uri.parse('https://openweathermap.org/');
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
            Text('The chance of rain', style: caption),
            const SizedBox(height: HiCoachShape.space4),
            const SizedBox(height: HiCoachShape.space4),
            const OpenWeatherLogo(),
            const SizedBox(height: HiCoachShape.space8),
            Text('Weather data provided by OpenWeather', style: body),
            _CreditLink(
              label: 'openweathermap.org',
              onTap: () => open(_openWeather),
            ),
            const SizedBox(height: HiCoachShape.space12),
            Text('The rain check and the forecast in words', style: caption),
            const SizedBox(height: HiCoachShape.space4),
            Text(
              "Contains information from the National Environment Agency's "
              'rainfall and weather forecast datasets, accessed from '
              'data.gov.sg, which is made available under the terms of the '
              'Singapore Open Data Licence version 1.0.',
              style: body,
            ),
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

/// OpenWeather's logo, which its credit must show. The logo's words are
/// white, so it sits as it is on an Ink tile rather than being recoloured.
class OpenWeatherLogo extends StatelessWidget {
  const OpenWeatherLogo({super.key});

  static const asset = 'assets/images/openweather_logo.png';

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: HiCoachShape.space12,
          vertical: HiCoachShape.space8,
        ),
        decoration: BoxDecoration(
          color: context.colors.ink,
          borderRadius: BorderRadius.circular(HiCoachShape.radiusSm),
        ),
        child: Image.asset(
          asset,
          height: 40,
          semanticLabel: 'OpenWeather logo',
          // A logo that can't be read leaves the words and the link.
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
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
      child: Semantics(
        link: true,
        label: label,
        excludeSemantics: true,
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
