import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../features/lesson/series_scope_sheet.dart'
    show SheetGrabber, showLessonSheet;
import 'apple_calendar_part.dart';
import '../widgets/whole_text.dart';
import 'phone_calendar.dart';
import 'phone_calendar_sync.dart';

// What the coach's and the student's calendar screens share for Apple
// Calendar on an iPhone (slice 9, pieces 5 and 6; spec, "Slice 9's
// choices"): iOS's answer, the Settings app, the question before a change
// and the way it is turned on.

/// Opens HiCoach's page in the iPhone's Settings app, where its calendar
/// access is changed (`app-settings:`, iOS's address for it). Tests replace
/// it.
final openAppSettingsProvider = Provider<Future<bool> Function()>(
  (_) =>
      () => launchUrl(Uri.parse('app-settings:')),
);

/// What iOS lets HiCoach do with the iPhone's calendars now. Read again when
/// the app comes back to the front (from the Settings app).
final appleAccessProvider = FutureProvider.autoDispose<CalendarAccess>(
  (ref) => ref.watch(phoneCalendarProvider).access(),
);

/// Asks first in a sheet with [words]; true once the person agrees. The
/// confirming button is red when it takes something away ([danger]).
Future<bool> askFirst(
  BuildContext context,
  CalendarSheetWords words, {
  bool danger = false,
}) async =>
    await showLessonSheet<bool>(
      context,
      (_) => CalendarAskSheet(words: words, danger: danger),
    ) ==
    true;

/// [askFirst] before Apple Calendar goes off, and its HiCoach calendar with it:
/// says so too when events the person added go, or when this phone can't tell
/// (it is on another iPhone).
Future<bool> askBeforeAppleGoes(
  BuildContext context,
  AppleCalendarPart apple,
  CalendarSheetWords words, {
  bool danger = false,
}) async {
  final sync = ProviderScope.containerOf(context)
      .read(phoneCalendarSyncProvider);
  final own = !apple.onThisIphone || await sync.ownEventsGo();
  if (!context.mounted) return false;
  final line = apple.ownEventsLine;
  return askFirst(
    context,
    own && line != null ? words.and(line) : words,
    danger: danger,
  );
}

/// "Use Apple Calendar" (or "Use this iPhone", [replace]): asks first in the
/// `replace_google` sheet when Google Calendar is connected
/// ([googleConnected]), or in the other iPhone's before it leaves that one,
/// then iOS's question when iOS hasn't asked yet
/// ([asking] is told while it shows), and calls [turnOn] with full access
/// only, also when the person has left the screen meanwhile. Refused or "Add
/// events only" stops there, for the screen to say so (it reads
/// [appleAccessProvider] again). Gives [turnOn]'s notice.
Future<String?> useAppleCalendar(
  BuildContext context, {
  required AppleCalendarPart apple,
  required bool googleConnected,
  required bool replace,
  required void Function(bool asking) asking,
  required Future<String?> Function({required bool replace}) turnOn,
}) async {
  final container = ProviderScope.containerOf(context);
  var replacing = replace;
  if (googleConnected && !replacing) {
    if (!await askFirst(context, apple.replaceGoogle)) return null;
    replacing = true;
  } else if (apple.otherIphone?.replace case final words? when replacing) {
    if (!await askBeforeAppleGoes(context, apple, words)) return null;
  }
  final phone = container.read(phoneCalendarProvider);
  var access = await phone.access();
  if (access == CalendarAccess.notAsked) {
    asking(true);
    try {
      access = await phone.ask();
    } finally {
      asking(false);
    }
  }
  container.invalidate(appleAccessProvider);
  if (access != CalendarAccess.full) return null;
  return turnOn(replace: replacing);
}

/// "Use Apple Calendar"; while iOS's question shows, it waits, with a
/// spinner in place of its icon.
class AppleUseButton extends StatelessWidget {
  const AppleUseButton({
    super.key,
    required this.label,
    required this.asking,
    required this.onPressed,
  });

  final String label;
  final bool asking;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return FilledButton.icon(
      key: const ValueKey('apple-use'),
      onPressed: onPressed,
      icon: asking
          ? SizedBox.square(
              key: const ValueKey('apple-asking'),
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: c.grey),
            )
          : const Icon(Symbols.event_available_rounded, size: 20),
      label: Text(label),
    );
  }
}

/// A sheet that asks first: the server's title, line and two buttons. The
/// confirming one is red when it takes something away ([danger]).
class CalendarAskSheet extends StatelessWidget {
  const CalendarAskSheet({
    super.key,
    required this.words,
    required this.danger,
  });

  final CalendarSheetWords words;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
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
          spacing: HiCoachShape.space16,
          children: [
            const SheetGrabber(),
            Semantics(
              header: true,
              child: HcWholeWords(
                words.title,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            HcWholeWords(
              words.line,
              style: HiCoachText.bodyText.copyWith(color: c.grey),
            ),
            if (danger)
              OutlinedButton(
                key: const ValueKey('calendar-sheet-confirm'),
                style: dangerButtonStyle(c),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(words.confirmLabel, textAlign: TextAlign.center),
              )
            else
              FilledButton(
                key: const ValueKey('calendar-sheet-confirm'),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(words.confirmLabel, textAlign: TextAlign.center),
              ),
            TextButton(
              key: const ValueKey('calendar-sheet-keep'),
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(words.keepLabel),
            ),
          ],
        ),
      ),
    );
  }
}
