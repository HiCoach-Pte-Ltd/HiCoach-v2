import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/auth/session_controller.dart';
import 'booking_models.dart';

/// The card after a first booking, waiting for the screen the booking lands
/// on ([at], its address). That screen takes it once and the holder is
/// empty again; nothing is kept on the phone.
typedef WaitingCalendarOffer = ({String at, CalendarOfferWords words});

final calendarOfferAfterBookingProvider =
    NotifierProvider<CalendarOfferAfterBooking, WaitingCalendarOffer?>(
      CalendarOfferAfterBooking.new,
    );

class CalendarOfferAfterBooking extends Notifier<WaitingCalendarOffer?> {
  @override
  WaitingCalendarOffer? build() {
    // A new sign-in starts from nothing.
    ref.watch(sessionControllerProvider);
    return null;
  }

  void hold(String at, CalendarOfferWords words) =>
      state = (at: at, words: words);

  void taken(WaitingCalendarOffer offer) {
    if (state == offer) state = null;
  }
}

/// A screen a booking can land on: [calendarOffer] is the card waiting for
/// [offerAt] when the screen opened (or while it stayed open under the
/// booking). It stays while the screen is open, also under a screen pushed
/// on top and popped again, and goes when the screen is closed or its button
/// is tapped.
mixin TakesCalendarOffer<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  String get offerAt;

  CalendarOfferWords? calendarOffer;

  @override
  void initState() {
    super.initState();
    final holder = ref.read(calendarOfferAfterBookingProvider.notifier);
    ref.listenManual(calendarOfferAfterBookingProvider, fireImmediately: true, (
      _,
      waiting,
    ) {
      if (waiting == null || waiting.at != offerAt) return;
      if (mounted) setState(() => calendarOffer = waiting.words);
      // Not while the screen is being built: providers can't change then.
      Future.microtask(() => holder.taken(waiting));
    });
  }

  /// The card's button: the calendar screen, and the card is gone.
  void openCalendar() {
    setState(() => calendarOffer = null);
    context.push(Routes.studentCalendar);
  }
}

/// hicoach.app's card after a first booking (`_calendar_offer.html.erb`): a
/// box with a title, a line and one button, in the server's words.
class CalendarOfferCard extends StatelessWidget {
  const CalendarOfferCard(this.words, {super.key, required this.onPressed});

  final CalendarOfferWords words;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      container: true,
      child: Container(
        key: const ValueKey('calendar-offer'),
        padding: const EdgeInsets.all(HiCoachShape.space16),
        decoration: BoxDecoration(
          color: c.paper,
          border: Border.all(color: c.line),
          borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space12,
          children: [
            Semantics(
              header: true,
              child: Text(
                words.title,
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
            ),
            Text(words.line, style: HiCoachText.label.copyWith(color: c.grey)),
            FilledButton(
              onPressed: onPressed,
              child: Text(words.buttonLabel, textAlign: TextAlign.center),
            ),
          ],
        ),
      ),
    );
  }
}
