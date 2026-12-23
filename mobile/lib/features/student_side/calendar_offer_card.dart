import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/auth/session_controller.dart';
import 'booking_models.dart';

/// What the screen a booking lands on ([at], its address) shows once: the
/// green tick, and the calendar card after a first booking. That screen takes
/// them and the holder is empty again; nothing is kept on the phone.
typedef WaitingAfterBooking = ({
  String at,
  BookingSentWords sent,
  CalendarOfferWords? offer,
});

final afterBookingProvider =
    NotifierProvider<AfterBooking, WaitingAfterBooking?>(AfterBooking.new);

class AfterBooking extends Notifier<WaitingAfterBooking?> {
  @override
  WaitingAfterBooking? build() {
    // A new sign-in starts from nothing.
    ref.watch(sessionControllerProvider);
    return null;
  }

  void hold(WaitingAfterBooking waiting) => state = waiting;

  void taken(WaitingAfterBooking waiting) {
    if (state == waiting) state = null;
  }
}

/// A screen a booking can land on: [bookingSent] and [calendarOffer] are what
/// waited for [landsAt] when the screen opened (or while it stayed open under
/// the booking). They stay while the screen is open, also under a screen
/// pushed on top and popped again, and go when the screen is closed; the
/// calendar card also when its button is tapped.
mixin TakesAfterBooking<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  String get landsAt;

  BookingSentWords? bookingSent;
  CalendarOfferWords? calendarOffer;

  @override
  void initState() {
    super.initState();
    final holder = ref.read(afterBookingProvider.notifier);
    ref.listenManual(afterBookingProvider, fireImmediately: true, (_, waiting) {
      if (waiting == null || waiting.at != landsAt) return;
      if (mounted) {
        setState(() {
          bookingSent = waiting.sent;
          calendarOffer = waiting.offer;
        });
      }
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
      explicitChildNodes: true,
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
