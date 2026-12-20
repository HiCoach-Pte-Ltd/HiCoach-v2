import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../app/web_links.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/ink_band.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/segmented_control.dart';
import '../../core/widgets/whole_text.dart';
import 'booking_coach.dart';
import 'find_coach_models.dart';
import 'review_widgets.dart';
import 'student_page.dart';
import 'student_providers.dart';

/// Find a coach in the app (slice 11, piece 8), from "Find a coach" on Home
/// and in Account, and from a hicoach.app/explore link: what hicoach.app's
/// page shows, from `GET /api/v1/student/explore`. The sport, the tags once
/// a sport is picked and the area; "Your favourites" first when there are
/// any; the coaches, 20 at a time, each opening their booking screen, with
/// the heart. Every word and every line of a card is the server's. A change
/// to a filter asks again at once. The area picked is kept on the phone and
/// sent the next time the screen opens. Under the filters, "Coaches" and
/// "Group classes" switch between the coaches and the classes anyone can
/// join (piece 9); a class opens its hicoach.app page in the browser.
class FindCoachScreen extends ConsumerStatefulWidget {
  const FindCoachScreen({super.key, this.query = const FindCoachQuery()});

  /// From the address (a hicoach.app/explore link's filters). With none,
  /// the screen opens on the area kept on the phone.
  final FindCoachQuery query;

  @override
  ConsumerState<FindCoachScreen> createState() => _FindCoachState();
}

class _FindCoachState extends ConsumerState<FindCoachScreen> {
  /// What is asked for; null until the kept area is read.
  FindCoachQuery? _query;

  /// The last page shown, so the filters stay while new filters load.
  FindCoachPage? _last;

  /// "Show more coaches" is on its way.
  bool _loadingMore = false;

  /// "Group classes" is picked on the switch; the filters stay as they are.
  bool _showClasses = false;

  @override
  void initState() {
    super.initState();
    if (!widget.query.isEmpty) {
      _query = widget.query;
    } else {
      _readKeptArea();
    }
  }

  /// A hicoach.app/explore link opened while this screen shows: the router
  /// keeps this screen, so the link's filters replace what was picked.
  @override
  void didUpdateWidget(FindCoachScreen old) {
    super.didUpdateWidget(old);
    if (widget.query != old.query && !widget.query.isEmpty) {
      setState(() {
        _query = widget.query;
        _loadingMore = false;
      });
    }
  }

  Future<void> _readKeptArea() async {
    String? area;
    try {
      area = await ref.read(lastAreaStoreProvider).read();
    } on Object {
      // Nothing kept that can be read: anywhere in Singapore.
    }
    if (!mounted) return;
    setState(() => _query = FindCoachQuery(area: area));
  }

  void _ask(FindCoachQuery query) => setState(() => _query = query);

  Future<void> _pickArea(FindCoachQuery shown, String? area) async {
    _ask(shown.withArea(area));
    final store = ref.read(lastAreaStoreProvider);
    try {
      area == null ? await store.clear() : await store.write(area);
    } on Object {
      // Not kept: the next visit opens on anywhere in Singapore.
    }
  }

  Future<void> _showMore(FindCoachQuery query) async {
    if (_loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      await ref.read(findCoachProvider(query).notifier).showMore();
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(refusalMessage(e))));
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _query;
    final state = query == null
        ? const AsyncLoading<FindCoachPage>()
        : ref.watch(findCoachProvider(query));
    final page = state.value;
    if (page != null) _last = page;
    final filters = _last;
    // What the server read the address as: a value off its lists is gone.
    // While new filters load, what was asked.
    final shown = page != null
        ? FindCoachQuery(
            sport: page.sport,
            tags: [
              for (final tag in page.tags)
                if (tag.picked) tag.key,
            ],
            area: page.area,
          )
        : query ?? const FindCoachQuery();
    return StudentBandPage(
      onRefresh: () async {
        if (query == null) return;
        // A pull reads the favourites again too, after a heart was pressed.
        ref.invalidate(findCoachProvider(query));
        await ref.read(findCoachProvider(query).future);
      },
      band: _Band(title: filters?.title, line: filters?.line),
      children: [
        if (filters?.banner case final banner?) _Banner(banner),
        if (filters != null)
          _Filters(
            page: filters,
            shown: shown,
            onAsk: _ask,
            onArea: (area) => _pickArea(shown, area),
          ),
        if (filters case FindCoachPage(
          :final coachesHeading,
          classesHeading: final classesHeading?,
        ))
          HcSegmentedControl(
            key: const ValueKey('find-coach-switch'),
            segments: [HcSegment(coachesHeading), HcSegment(classesHeading)],
            selectedIndex: _showClasses ? 1 : 0,
            onChanged: (i) => setState(() => _showClasses = i == 1),
          ),
        if (page == null)
          StudentNotLoaded(
            state: state,
            failed: "Couldn't load the coaches.",
            onRetry: () {
              if (query != null) ref.invalidate(findCoachProvider(query));
            },
          )
        else if (_showClasses && page.classesHeading != null)
          _Classes(page)
        else ...[
          if (page.favourites.isNotEmpty)
            _Cards(heading: page.favouritesHeading, cards: page.favourites),
          if (page.empty case final empty?)
            HcEmptyStateCard(
              title: page.coachesHeading,
              text: empty.line,
              actionLabel: empty.clearTagsLabel,
              onAction: empty.clearTagsLabel == null
                  ? null
                  : () => _ask(shown.withoutTags()),
            )
          else
            _Cards(heading: page.coachesHeading, cards: page.coaches),
          if (page.nextPage != null)
            OutlinedButton(
              key: const ValueKey('find-coach-more'),
              onPressed: _loadingMore ? null : () => _showMore(query!),
              child: Text(page.moreLabel),
            ),
        ],
      ],
    );
  }
}

/// The banner HiCoach staff put up (slice 11, piece 10), read out by its
/// words. Its hicoach.app page opens in the app when the app has that screen,
/// else in the browser; any other address opens nothing. An image that
/// doesn't load shows its words in its place, as a web page does.
class _Banner extends ConsumerWidget {
  const _Banner(this.banner);

  final FindCoachBanner banner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final radius = BorderRadius.circular(HiCoachShape.radiusLg);
    final link = switch (banner.linkUrl) {
      final url? => Uri.tryParse(url),
      null => null,
    };
    final open =
        link != null &&
            isOwnPage(link, serverHost: ref.read(serverHostProvider))
        ? () {
            final screen = link.host == webHost ? appScreenFor(link) : null;
            if (screen != null) {
              context.push(screen);
            } else {
              ref.read(openInBrowserProvider)(link);
            }
          }
        : null;
    return Semantics(
      key: const ValueKey('find-coach-banner'),
      container: true,
      image: true,
      link: open != null,
      label: banner.altText,
      onTap: open,
      excludeSemantics: true,
      child: HcPressable(
        onTap: open,
        radius: radius,
        builder: (context, _) => ClipRRect(
          borderRadius: radius,
          child: Image.network(
            banner.imageUrl,
            width: double.infinity,
            fit: BoxFit.fitWidth,
            webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
            errorBuilder: (context, _, _) {
              final c = context.colors;
              return Container(
                width: double.infinity,
                padding: const EdgeInsets.all(HiCoachShape.space16),
                decoration: BoxDecoration(
                  color: c.paper2,
                  border: Border.all(color: c.line),
                  borderRadius: radius,
                ),
                child: Text(
                  banner.altText,
                  style: HiCoachText.bodyText.copyWith(color: c.ink),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The dark top: Back, and the screen's title with its line once read.
class _Band extends StatelessWidget {
  const _Band({required this.title, required this.line});

  final String? title;
  final String? line;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (title, line) = (this.title, this.line);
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
            child: IconButton(
              tooltip: 'Back',
              style: inkFocusRing(c),
              onPressed: () => context.canPop()
                  ? context.pop()
                  : context.go(Routes.studentHome),
              icon: Icon(Symbols.chevron_left_rounded, color: c.paper),
            ),
          ),
          if (title != null)
            Semantics(
              header: true,
              child: Text(
                title,
                style: HiCoachText.title1.copyWith(color: c.paper),
              ),
            ),
          if (line != null)
            Text(
              line,
              style: HiCoachText.bodyText.copyWith(color: c.greyOnDark),
            ),
        ],
      ),
    );
  }
}

/// The sport, the tags once a sport is picked, and the area, on one card.
class _Filters extends StatelessWidget {
  const _Filters({
    required this.page,
    required this.shown,
    required this.onAsk,
    required this.onArea,
  });

  final FindCoachPage page;
  final FindCoachQuery shown;
  final ValueChanged<FindCoachQuery> onAsk;
  final ValueChanged<String?> onArea;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // The area kept on the phone may be one the server no longer lists.
    final area = page.areas.any((a) => a.key == shown.area) ? shown.area : null;
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space16,
        children: [
          _Group(
            label: page.sportLabel,
            chips: [
              for (final sport in page.sports)
                _PickChip(
                  key: ValueKey('sport-${sport.key}'),
                  label: sport.name,
                  picked: sport.key == shown.sport,
                  onTap: () => onAsk(shown.withSport(sport.key)),
                ),
            ],
          ),
          if (page.tags.isNotEmpty)
            _Group(
              label: page.tagsLabel,
              hint: page.tagsHint,
              checkboxes: true,
              chips: [
                for (final tag in page.tags)
                  _PickChip(
                    key: ValueKey('tag-${tag.key}'),
                    label: tag.label,
                    picked: shown.tags.contains(tag.key),
                    checkbox: true,
                    onTap: () => onAsk(
                      shown.withTag(tag.key, !shown.tags.contains(tag.key)),
                    ),
                  ),
              ],
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              // A screen reader hears the list by its name: "Your area,
              // Tampines".
              MergeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 6,
                  children: [
                    Text(
                      page.areaLabel,
                      style: HiCoachText.labelStrong.copyWith(color: c.ink),
                    ),
                    DropdownButtonFormField<String?>(
                      key: ValueKey('find-coach-area-$area'),
                      initialValue: area,
                      isExpanded: true,
                      // Rows in the list grow with large text; the area
                      // picked stays on one line, smaller if need be, as the
                      // box shows one line ("Anywhere in" was all of it).
                      itemHeight: null,
                      selectedItemBuilder: (context) => [
                        for (final a in page.areas)
                          HcWholeText(
                            a.name,
                            style: HiCoachText.bodyText.copyWith(color: c.ink),
                          ),
                      ],
                      items: [
                        for (final a in page.areas)
                          DropdownMenuItem(value: a.key, child: Text(a.name)),
                      ],
                      onChanged: (key) {
                        if (key != area) onArea(key);
                      },
                    ),
                  ],
                ),
              ),
              Text(
                page.areaHint,
                style: HiCoachText.label.copyWith(color: c.grey),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A filter's name, its line, and its chips.
class _Group extends StatelessWidget {
  const _Group({
    required this.label,
    required this.chips,
    this.hint,
    this.checkboxes = false,
  });

  final String label;
  final String? hint;
  final List<Widget> chips;
  final bool checkboxes;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Semantics(
          header: true,
          child: Text(
            label,
            style: HiCoachText.labelStrong.copyWith(color: c.ink),
          ),
        ),
        if (hint case final hint?)
          Text(hint, style: HiCoachText.label.copyWith(color: c.grey)),
        Wrap(
          spacing: HiCoachShape.space8,
          runSpacing: HiCoachShape.space8,
          children: chips,
        ),
      ],
    );
  }
}

/// A sport (one at a time) or a tag (any number) to pick: Paper with a Grey
/// edge; once picked, Emerald 50 with an Emerald 700 edge and a tick, so it
/// is never told by colour alone. 44 tall at least.
class _PickChip extends StatelessWidget {
  const _PickChip({
    super.key,
    required this.label,
    required this.picked,
    required this.onTap,
    this.checkbox = false,
  });

  final String label;
  final bool picked;
  final VoidCallback onTap;

  /// A tag, ticked and unticked; a sport is picked like a radio button.
  final bool checkbox;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radius = BorderRadius.circular(HiCoachShape.radiusMd);
    return Semantics(
      button: !checkbox,
      checked: checkbox ? picked : null,
      inMutuallyExclusiveGroup: !checkbox,
      selected: !checkbox && picked,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: HcPressable(
        onTap: onTap,
        radius: radius,
        builder: (context, pressed) => Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space12,
            vertical: HiCoachShape.space8,
          ),
          decoration: BoxDecoration(
            color: picked || pressed ? c.emerald50 : c.paper,
            border: Border.all(
              color: pressed
                  ? c.emerald600
                  : picked
                  ? c.emerald700
                  : c.grey,
              width: picked ? 2 : 1,
            ),
            borderRadius: radius,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: HiCoachShape.space4,
            children: [
              if (picked)
                Icon(Symbols.check_rounded, size: 16, color: c.emerald800),
              Flexible(
                child: Text(
                  label,
                  style: HiCoachText.labelStrong.copyWith(
                    color: picked ? c.emerald800 : c.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Your favourites" or "Coaches", and its cards.
class _Cards extends StatelessWidget {
  const _Cards({required this.heading, required this.cards});

  final String heading;
  final List<CoachCard> cards;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: HiCoachShape.space8,
    children: [
      HcSectionLabel(heading),
      for (final card in cards) _CoachCardView(card),
    ],
  );
}

/// "Group classes": the rows, or the server's line for none.
class _Classes extends StatelessWidget {
  const _Classes(this.page);

  final FindCoachPage page;

  @override
  Widget build(BuildContext context) {
    final heading = page.classesHeading!;
    if (page.classes.isEmpty) {
      return HcEmptyStateCard(title: heading, text: page.classesEmpty ?? '');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        HcSectionLabel(heading),
        for (final row in page.classes) _ClassRowView(row),
      ],
    );
  }
}

/// A class, as on the coach's booking page: when, what, with whom, where and
/// how far, the places left and the price. A tap opens its hicoach.app page
/// in the browser (the app's class screen is for a class the family is in),
/// which the icon at the right says; a screen reader hears the row as one
/// button.
class _ClassRowView extends ConsumerWidget {
  const _ClassRowView(this.row);

  final ClassRow row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final radius = BorderRadius.circular(HiCoachShape.radiusLg);
    void open() {
      final uri = Uri.tryParse(row.webUrl);
      if (uri != null) ref.read(sharingProvider).open(uri);
    }

    Text line(String text, {Color? color}) =>
        Text(text, style: HiCoachText.label.copyWith(color: color ?? c.ink));
    return MergeSemantics(
      child: Semantics(
        button: true,
        onTap: open,
        child: HcPressable(
          onTap: open,
          radius: radius,
          builder: (context, pressed) => Container(
            padding: const EdgeInsets.all(HiCoachShape.space16),
            decoration: BoxDecoration(
              color: pressed ? c.emerald50 : c.paper,
              border: Border.all(color: pressed ? c.emerald600 : c.line),
              borderRadius: radius,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: HiCoachShape.space8,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      line(row.whenLine, color: c.grey),
                      Text(
                        row.title,
                        style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                      ),
                      line(row.coachLine),
                      line(row.locationName),
                      if (row.distanceLine case final distance?)
                        line(distance, color: c.grey),
                      Text(
                        row.placesLine,
                        style: HiCoachText.labelStrong.copyWith(color: c.ink),
                      ),
                      line(row.priceLine),
                      if (row.firstLine case final first?) line(first),
                    ],
                  ),
                ),
                ExcludeSemantics(
                  child: Icon(
                    Symbols.open_in_new_rounded,
                    size: 20,
                    color: c.grey,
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

/// A coach, as hicoach.app's card: the photo, the name, the badge, the
/// rating, the sports with their rates, the distance and the tags. The card
/// opens the coach's booking screen, and a screen reader hears it by the
/// coach's name first; the heart beside it is a button of its own.
class _CoachCardView extends StatelessWidget {
  const _CoachCardView(this.card);

  final CoachCard card;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radius = BorderRadius.circular(HiCoachShape.radiusLg);
    void open() => context.push(Routes.studentBook(card.slug));
    return Container(
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: c.line),
        borderRadius: radius,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: MergeSemantics(
              child: Semantics(
                button: true,
                onTap: open,
                child: HcPressable(
                  onTap: open,
                  radius: radius,
                  builder: (context, pressed) => Container(
                    padding: const EdgeInsets.fromLTRB(
                      HiCoachShape.space16,
                      HiCoachShape.space16,
                      HiCoachShape.space8,
                      HiCoachShape.space16,
                    ),
                    decoration: BoxDecoration(
                      color: pressed ? c.emerald50 : null,
                      borderRadius: radius,
                    ),
                    child: _CardWords(card),
                  ),
                ),
              ),
            ),
          ),
          if (card.heart case final heart?)
            Padding(
              padding: const EdgeInsets.only(
                top: HiCoachShape.space4,
                right: HiCoachShape.space4,
              ),
              child: FavouriteHeart(
                key: ValueKey('heart-${card.slug}'),
                slug: card.slug,
                on: heart.on,
                label: heart.label,
              ),
            ),
        ],
      ),
    );
  }
}

class _CardWords extends StatelessWidget {
  const _CardWords(this.card);

  final CoachCard card;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HiCoachShape.space12,
      children: [
        HcAvatar(name: card.name, photoUrl: card.photoUrl, size: 56),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Text(
                card.name,
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
              if (card.badge case final badge?)
                Semantics(
                  label: badge.spoken,
                  child: ExcludeSemantics(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            color: c.emerald500,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Symbols.check_rounded,
                            size: 14,
                            weight: 700,
                            color: c.ink,
                          ),
                        ),
                        Flexible(
                          child: Text(
                            badge.label,
                            style: HiCoachText.labelStrong.copyWith(
                              color: c.emerald700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              RatingLine(card.rating),
              for (final line in card.sportLines)
                Text(line, style: HiCoachText.label.copyWith(color: c.ink)),
              if (card.distanceLine case final distance?)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: HiCoachShape.space4,
                  children: [
                    Icon(Symbols.location_on_rounded, size: 16, color: c.grey),
                    Flexible(
                      child: Text(
                        distance,
                        style: HiCoachText.label.copyWith(color: c.grey),
                      ),
                    ),
                  ],
                ),
              if (card.tags.isNotEmpty) CoachTagChips(tags: card.tags),
            ],
          ),
        ),
      ],
    );
  }
}
