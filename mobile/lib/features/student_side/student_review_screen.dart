import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/ink_band.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/phone_back.dart';
import '../../core/widgets/whole_text.dart';
import '../lesson/series_scope_sheet.dart' show showLessonSheet;
import 'report_widgets.dart';
import 'review_models.dart';
import 'review_widgets.dart';
import 'student_lesson_screen.dart' show StudentNotice;
import 'student_page.dart';
import 'student_providers.dart';

/// Rating coach [slug] (slice 11, piece 6a), from "Rate Daniel" on a taught
/// lesson or on the coach's card on Home: five stars and a few words, saved
/// at once, changed in place, or deleted once a sheet has asked, as on
/// hicoach.app. Before a lesson is taught, the API's reason and "Book a
/// lesson" stand in place of the form. Every word is the API's.
class StudentReviewScreen extends ConsumerStatefulWidget {
  const StudentReviewScreen({super.key, required this.slug});

  final String slug;

  @override
  ConsumerState<StudentReviewScreen> createState() => _ReviewState();
}

class _ReviewState extends ConsumerState<StudentReviewScreen> {
  /// The stars picked; null until one is.
  int? _stars;
  final _words = TextEditingController();
  bool _anonymous = false;

  /// What the form was filled with.
  ({int? stars, String words, bool anonymous}) _shown = (
    stars: null,
    words: '',
    anonymous: false,
  );

  /// The form shows the review as last read once, then what is picked and
  /// typed.
  bool _filled = false;

  /// A save or delete is on its way: the form is off until it lands, so a
  /// double tap sends once.
  bool _sending = false;
  String? _notice;
  String? _refusal;

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  void _fill(ReviewScreen screen) {
    _stars = screen.review?.stars;
    _words.text = screen.review?.words ?? '';
    _anonymous = screen.review?.anonymous ?? false;
    _shown = (stars: _stars, words: _words.text, anonymous: _anonymous);
  }

  Future<void> _send(
    Future<({String notice, bool gone})> Function(ReviewController) send,
  ) async {
    if (_sending) return;
    final provider = reviewScreenProvider(widget.slug);
    setState(() {
      _sending = true;
      _notice = null;
      _refusal = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final reviews = ref.read(provider.notifier);
    try {
      final answer = await keepUntilDone(
        context,
        provider,
        () => send(reviews),
      );
      final open = stillOpen(this);
      if (!open || answer.gone) sayNotice(messenger, answer.notice);
      if (!open) return;
      // The coach's screens are gone: back, with the API's notice.
      if (answer.gone) return _leave();
      setState(() {
        _notice = answer.notice;
        if (ref.read(provider).value case final screen?) _fill(screen);
      });
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      if (e is ApiError && e.status == 401) return;
      setState(() => _refusal = refusalMessage(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _save() => _send(
    (c) async => (
      notice: await c.save(
        _stars,
        _words.text,
        anonymous: _anonymous,
        changed: [
          if (_stars != _shown.stars) 'stars',
          if (_words.text != _shown.words) 'words',
          if (_anonymous != _shown.anonymous) 'anonymous',
        ],
      ),
      gone: false,
    ),
  );

  /// Asks first: a deleted review can't be brought back.
  Future<void> _delete(ReviewScreen screen) async {
    final sure = await showLessonSheet<bool>(
      context,
      (_) => SureSheet(
        label: screen.deleteLabel,
        title: screen.deleteQuestion,
        line: screen.deleteLine,
      ),
    );
    if (sure != true || !mounted) return;
    await _send((c) => c.delete());
  }

  void _leave() =>
      context.canPop() ? context.pop() : context.go(Routes.studentHome);

  @override
  Widget build(BuildContext context) {
    final provider = reviewScreenProvider(widget.slug);
    final state = ref.watch(provider);
    final screen = state.value;
    if (screen != null && !_filled) {
      _filled = true;
      _fill(screen);
    }
    return StudentBandPage(
      onRefresh: () => ref.refresh(provider.future),
      band: ReviewBand(title: screen?.title, coach: screen?.coach),
      children: screen == null
          ? [
              StudentNotLoaded(
                state: state,
                failed: state.error is ApiError
                    ? refusalMessage(state.error!)
                    : "Couldn't load your review.",
                onRetry: () => ref.invalidate(provider),
              ),
            ]
          : _body(screen),
    );
  }

  List<Widget> _body(ReviewScreen screen) {
    final c = context.colors;
    final review = screen.review;
    return [
      if (_notice case final notice?) StudentNotice(notice),
      if (screen.refusal case final refusal?) ...[
        Text(refusal.line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
        OutlinedButton(
          onPressed: () => context.push(Routes.studentBook(refusal.booking)),
          child: Text(refusal.bookLabel),
        ),
      ] else ...[
        if (review != null)
          Text(
            review.writtenLine,
            style: HiCoachText.bodyText.copyWith(color: c.ink),
          ),
        Container(
          padding: const EdgeInsets.all(HiCoachShape.space16),
          decoration: BoxDecoration(
            color: c.paper,
            border: Border.all(color: c.line),
            borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: HiCoachShape.space16,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: HiCoachShape.space4,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      screen.starsLegend,
                      style: HiCoachText.label.copyWith(color: c.ink),
                    ),
                  ),
                  // Out by the buttons' padding, so the first star lines up
                  // with the words under it.
                  Transform.translate(
                    offset: const Offset(-HiCoachShape.space4, 0),
                    // No gap between them, or the fifth drops to a second line
                    // on a phone 320 wide.
                    child: Wrap(
                      children: [
                        for (final choice in screen.starChoices)
                          StarButton(
                            spoken: choice.spoken,
                            filled: (_stars ?? 0) >= choice.value,
                            selected: _stars == choice.value,
                            onPressed: _sending
                                ? null
                                : () => setState(() {
                                    _stars = choice.value;
                                    _refusal = null;
                                  }),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: HiCoachShape.space4,
                children: [
                  HcTextField(
                    label: screen.wordsLabel,
                    controller: _words,
                    saved: screen.review?.words ?? '',
                    enabled: !_sending,
                    maxLength: screen.wordsMax,
                    maxLines: 6,
                    keyboardType: TextInputType.multiline,
                    textCapitalization: TextCapitalization.sentences,
                  ),
                  Text(
                    screen.wordsHint,
                    style: HiCoachText.caption.copyWith(color: c.grey),
                  ),
                ],
              ),
              // Its own Material: a ListTile can't draw its ink through the
              // box's colour. Merged, so the words and the tick are read as
              // one.
              MergeSemantics(
                child: Material(
                  type: MaterialType.transparency,
                  child: CheckboxListTile(
                    value: _anonymous,
                    onChanged: _sending
                        ? null
                        : (on) => setState(() => _anonymous = on == true),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    activeColor: c.emerald700,
                    title: HcWholeWords(
                      screen.anonymousLabel,
                      style: HiCoachText.label.copyWith(color: c.ink),
                    ),
                    subtitle: HcWholeWords(
                      screen.anonymousHint,
                      style: HiCoachText.caption.copyWith(color: c.grey),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_refusal case final refusal?) StudentRefusal(refusal),
        FilledButton(
          onPressed: _sending ? null : _save,
          child: HcWholeWords(screen.saveLabel, textAlign: TextAlign.center),
        ),
        if (review != null)
          OutlinedButton(
            onPressed: _sending ? null : () => _delete(screen),
            style: dangerButtonStyle(c, ready: !_sending),
            child: HcWholeWords(
              screen.deleteLabel,
              textAlign: TextAlign.center,
            ),
          ),
      ],
    ];
  }
}

/// One of the five stars: a 48px button a screen reader hears as "4 stars",
/// selected when it is the one picked. The stars up to the one picked are
/// filled in Emerald 700 and the rest outlined in Grey, as on hicoach.app, so
/// the choice never rests on colour alone.
class StarButton extends StatelessWidget {
  const StarButton({
    super.key,
    required this.spoken,
    required this.filled,
    required this.selected,
    required this.onPressed,
  });

  final String spoken;
  final bool filled;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return MergeSemantics(
      child: Semantics(
        label: spoken,
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: IconButton(
          onPressed: onPressed,
          style:
              IconButton.styleFrom(
                minimumSize: const Size.square(HiCoachShape.tapTarget),
                fixedSize: const Size.square(HiCoachShape.tapTarget),
                padding: EdgeInsets.zero,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(
                    Radius.circular(HiCoachShape.radiusMd),
                  ),
                ),
                hoverColor: c.emerald50,
                highlightColor: c.emerald100,
              ).copyWith(
                side: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.focused)
                      ? BorderSide(color: c.emerald700, width: 2)
                      : null,
                ),
              ),
          icon: Icon(
            Symbols.star_rounded,
            fill: filled ? 1 : 0,
            size: 36,
            color: filled ? c.emerald700 : c.grey,
          ),
        ),
      ),
    );
  }
}

/// Every review of coach [slug] that shows (slice 11, piece 6a), from "Show
/// all reviews" on their booking screen: the rating, then the reviews, the
/// last changed first, 20 at a time with "Older reviews" for the next.
class StudentReviewsScreen extends ConsumerStatefulWidget {
  const StudentReviewsScreen({super.key, required this.slug});

  final String slug;

  @override
  ConsumerState<StudentReviewsScreen> createState() => _ReviewsState();
}

class _ReviewsState extends ConsumerState<StudentReviewsScreen> {
  bool _loadingMore = false;
  String? _moreFailed;

  Future<void> _more() async {
    if (_loadingMore) return;
    setState(() {
      _loadingMore = true;
      _moreFailed = null;
    });
    try {
      await ref.read(coachReviewsProvider(widget.slug).notifier).showMore();
    } on Object catch (e) {
      if (mounted) setState(() => _moreFailed = refusalMessage(e));
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = coachReviewsProvider(widget.slug);
    final state = ref.watch(provider);
    final page = state.value;
    return StudentBandPage(
      onRefresh: () => ref.refresh(provider.future),
      band: ReviewBand(title: page?.heading ?? 'Reviews', coach: page?.coach),
      children: page == null
          ? [
              StudentNotLoaded(
                state: state,
                failed: state.error is ApiError
                    ? refusalMessage(state.error!)
                    : "Couldn't load the reviews.",
                onRetry: () => ref.invalidate(provider),
              ),
            ]
          : [
              if (page.reviews.isEmpty)
                HcEmptyStateCard(
                  title: page.rating.line,
                  text: '',
                  actionLabel: 'Book a lesson',
                  onAction: () => context.push(Routes.studentBook(widget.slug)),
                )
              else
                RatingLine(page.rating),
              for (final review in page.reviews)
                ReportableReview(review, slug: widget.slug, words: page.report),
              if (_moreFailed case final failed?) StudentRefusal(failed),
              if (page.nextPage != null)
                OutlinedButton(
                  onPressed: _loadingMore ? null : _more,
                  child: Text(page.olderLabel),
                ),
            ],
    );
  }
}

/// The dark top of both review screens: Back, then the coach's photo beside
/// the heading and the coach's name, once the API has them.
class ReviewBand extends StatelessWidget {
  const ReviewBand({super.key, required this.title, required this.coach});

  final String? title;
  final ReviewCoach? coach;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (title, coach) = (this.title, this.coach);
    return HcInkBand(
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space12,
        HiCoachShape.space20,
        HiCoachShape.space20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [
          Transform.translate(
            offset: const Offset(-HiCoachShape.space12, 0),
            child: HcPhoneBack(
              onBack: () => context.canPop()
                  ? context.pop()
                  : context.go(Routes.studentHome),
              builder: (back) => IconButton(
                tooltip: 'Back',
                onPressed: back,
                icon: Icon(Symbols.chevron_left_rounded, color: c.paper),
              ),
            ),
          ),
          if (title != null)
            Row(
              spacing: HiCoachShape.space12,
              children: [
                if (coach != null)
                  HcAvatar(
                    name: coach.name,
                    photoUrl: coach.photoUrl,
                    onDark: true,
                    size: 48,
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      HcPageName(
                        child: HcWholeWords(
                          title,
                          style: HiCoachText.title2.copyWith(color: c.paper),
                        ),
                      ),
                      if (coach != null)
                        HcWholeWords(
                          coach.name,
                          style: HiCoachText.label.copyWith(
                            color: c.greyOnDark,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
