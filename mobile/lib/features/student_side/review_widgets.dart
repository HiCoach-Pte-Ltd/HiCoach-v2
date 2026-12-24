import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/widgets/whole_text.dart';
import 'review_models.dart';

// Ratings and reviews as hicoach.app draws them (web/shared/_rating and
// _review): the star is the rating itself, filled in Emerald 700 on Paper
// (Emerald 400 on the Ink band), so a count is told by shape as well as
// colour. The number is in Sora, as the brand sets numbers.

/// "4.8 (12 reviews)" after a filled star, which a screen reader hears as
/// "Rated 4.8 out of 5 from 12 reviews"; with none, "No reviews yet" alone.
class RatingLine extends StatelessWidget {
  const RatingLine(this.rating, {super.key, this.onDark = false});

  final CoachRating rating;

  /// On the Ink band.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (rating.count == 0) {
      return Text(
        rating.line,
        style: HiCoachText.label.copyWith(
          color: onDark ? c.greyOnDark : c.grey,
        ),
      );
    }
    return Semantics(
      container: true,
      label: rating.spoken,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: HiCoachShape.space4,
          children: [
            Icon(
              Symbols.star_rounded,
              fill: 1,
              size: 16,
              color: onDark ? c.emerald400 : c.emerald700,
            ),
            Flexible(
              child: HcWholeWords(
                rating.line,
                style: HiCoachText.labelStrong.copyWith(
                  fontFamily: HiCoachText.display,
                  color: onDark ? c.paper : c.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Five stars, filled up to [stars] and outlined after, heard as [spoken].
class ReviewStars extends StatelessWidget {
  const ReviewStars({super.key, required this.stars, required this.spoken});

  final int stars;
  final String spoken;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      container: true,
      label: spoken,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 2,
          children: [
            for (var star = 1; star <= 5; star++)
              Icon(
                Symbols.star_rounded,
                fill: star <= stars ? 1 : 0,
                size: 20,
                color: c.emerald700,
              ),
          ],
        ),
      ),
    );
  }
}

/// One review: who wrote it and when it last changed on one row, the stars,
/// then the words with their line breaks, and [footer] under them (the
/// coach's Report).
class ReviewCard extends StatelessWidget {
  const ReviewCard(this.review, {super.key, this.footer});

  final ShownReview review;
  final Widget? footer;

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
        spacing: HiCoachShape.space8,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: HiCoachShape.space12,
            runSpacing: HiCoachShape.space4,
            children: [
              Text(
                review.author,
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
              Text(
                review.changed,
                style: HiCoachText.caption.copyWith(color: c.grey),
              ),
            ],
          ),
          ReviewStars(stars: review.stars, spoken: review.starsSpoken),
          if (review.words case final words?)
            Text(words, style: HiCoachText.bodyText.copyWith(color: c.ink)),
          ?footer,
        ],
      ),
    );
  }
}
