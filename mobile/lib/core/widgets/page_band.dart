import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../layout/wide_layout.dart';
import 'ink_band.dart';
import 'leave_page_stub.dart'
    if (dart.library.js_interop) 'leave_page_web.dart';
import 'page_foot.dart';
import 'page_list.dart';
import 'phone_back.dart';
import 'whole_text.dart';

/// Goes back from a page, or to [back] when it was opened by its address.
void leavePage(BuildContext context, String back) =>
    context.canPop() ? context.pop() : context.go(back);

/// Opens [route] in this page's place, in the browser's history too: Back
/// would come to this page, which goes on to [route] again.
void replacePage(BuildContext context, String route, {Object? extra}) =>
    Router.neglect(context, () => context.pushReplacement(route, extra: extra));

/// Leaves a form that was saved, as [leavePage] does, answering [result]. The
/// page it goes to takes the form's place in the browser's history: Back would
/// open the form again, empty.
Future<void> leaveSaved(BuildContext context, String back, [Object? result]) =>
    moveOn(
      context,
      () => context.canPop() ? context.pop(result) : context.go(back),
    );

/// Opens what a form just made at [route], in the form's place in the
/// browser's history too ([leaveSaved]).
Future<void> openSaved(BuildContext context, String route) =>
    moveOn(context, () => context.go(route));

/// Makes [move] from a page that is done with, whose place in the browser's
/// history the next page takes. When the entry before it is that same page,
/// the browser goes back to it, or one Back would seem to do nothing; pages
/// that are [over] too may lie between. The answer comes once it is there.
Future<void> moveOn(
  BuildContext context,
  VoidCallback move, {
  bool Function(String path)? over,
}) {
  Router.neglect(context, move);
  return stepBackInHistory((pages, at) => stepsToSame(pages, at, over: over));
}

/// How far back in [pages] the one open now, [at], was open before, with only
/// pages that are [over] between; 0 when it wasn't.
@visibleForTesting
int stepsToSame(List<Uri> pages, int at, {bool Function(String path)? over}) {
  for (var i = at - 1; i >= 0; i--) {
    if (pages[i] == pages[at]) return at - i;
    if (!(over?.call(pages[i].path) ?? false)) return 0;
  }
  return 0;
}

/// The top of every page opened from another (docs/brand.md, "One kind of page
/// top"): Back with an optional [trailing] at the right, then [title] as the
/// heading, [about] under it and [below] last. Before the page has loaded only
/// Back shows. Dark on a phone; on a computer the menu beside it is the dark
/// area, so it is drawn on the page.
class HcPageBand extends StatelessWidget {
  const HcPageBand({
    super.key,
    required this.onBack,
    this.close = false,
    this.lead,
    this.trailing,
    this.title,
    this.about,
    this.below,
    this.joined = false,
  });

  /// Null while leaving is off (something is being sent).
  final VoidCallback? onBack;

  /// A cross that says Close, for a step that is given up rather than left.
  final bool close;

  /// Stands where Back does, on a page there is no way back from.
  final Widget? lead;
  final Widget? trailing;
  final String? title;
  final String? about;
  final Widget? below;

  /// The dark area carries on under it, so its lower corners are square.
  final bool joined;

  /// Whether the band is dark here, for what goes in [trailing] and [below].
  static bool darkOf(BuildContext context) => !HcLayout.wideOf(context);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = darkOf(context);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            lead ?? _BackButton(onPressed: onBack, close: close, dark: dark),
            if (trailing case final trailing?)
              Expanded(
                child: Align(alignment: Alignment.centerRight, child: trailing),
              ),
          ],
        ),
        if (title case final title?) ...[
          const SizedBox(height: HiCoachShape.space8),
          HcPageName(
            child: HcWholeWords(
              title,
              style: HiCoachText.title1.copyWith(color: dark ? c.paper : c.ink),
            ),
          ),
        ],
        if (about case final about?) ...[
          const SizedBox(height: HiCoachShape.space4),
          HcWholeWords(
            about,
            style: HiCoachText.bodyText.copyWith(
              color: dark ? c.greyOnDark : c.grey,
            ),
          ),
        ],
        if (below case final below?) ...[
          const SizedBox(height: HiCoachShape.space12),
          below,
        ],
      ],
    );
    const padding = EdgeInsets.fromLTRB(
      HiCoachShape.space20,
      HiCoachShape.space12,
      HiCoachShape.space20,
      HiCoachShape.space20,
    );
    return dark
        ? HcInkBand(padding: padding, joined: joined, child: content)
        : Padding(padding: padding.copyWith(bottom: 0), child: content);
  }
}

/// A page's title. TalkBack also says it as the page opens, if it is there by
/// then: one that waits for the server isn't said. VoiceOver starts at the top
/// of the page instead, as under Flutter's own AppBar.
class HcPageName extends StatelessWidget {
  const HcPageName({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    namesRoute: defaultTargetPlatform == TargetPlatform.android ? true : null,
    child: child,
  );
}

/// Back, or a cross that says Close.
class _BackButton extends StatelessWidget {
  const _BackButton({
    required this.onPressed,
    required this.dark,
    this.close = false,
  });

  final VoidCallback? onPressed;
  final bool dark;
  final bool close;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // The arrow's own space lines it up with the edge.
    return Transform.translate(
      offset: const Offset(-HiCoachShape.space12, 0),
      child: HcPhoneBack(
        onBack: onPressed,
        builder: (back) => IconButton(
          tooltip: close ? 'Close' : 'Back',
          onPressed: back,
          icon: Icon(
            close ? Symbols.close_rounded : Symbols.chevron_left_rounded,
          ),
          color: dark ? c.paper : c.ink,
          disabledColor: c.grey,
          style: ButtonStyle(side: hcButtonSide(c, onDark: dark)),
        ),
      ),
    );
  }
}

/// A tab's screen, which has no Back of its own. Opened over another screen, as
/// from the list of notices, it gets Back in a row above it; as a tab it is
/// shown as it is. [dark] says its top is the dark area, which the row then
/// joins on a phone.
class HcTabPage extends StatelessWidget {
  const HcTabPage({
    super.key,
    this.dark = true,
    this.wideSide = HiCoachShape.space32,
    required this.child,
  });

  final bool dark;

  /// How far in the tab's title stands on a computer, where Back lines up with it.
  final double wideSide;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!(ModalRoute.canPopOf(context) ?? false)) return child;
    final c = context.colors;
    final dark = this.dark && HcPageBand.darkOf(context);
    final side = HcLayout.wideOf(context) ? wideSide : HiCoachShape.space20;
    final back = Padding(
      padding: EdgeInsets.fromLTRB(side, HiCoachShape.space8, side, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: _BackButton(onPressed: () => context.pop(), dark: dark),
      ),
    );
    return Material(
      color: c.paper2,
      child: Column(
        children: [
          if (dark)
            HcInkBand(padding: EdgeInsets.zero, joined: true, child: back)
          else
            SafeArea(bottom: false, child: back),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

/// The top of a tab that is a list (docs/brand.md, "One dark area per screen"):
/// its [title], [about] under it and [trailing] at the right. It stays in place
/// while the list scrolls. Dark on a phone, drawn on the page on a computer.
class HcTabBand extends StatelessWidget {
  const HcTabBand({super.key, required this.title, this.about, this.trailing});

  final String title;
  final String? about;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = HcPageBand.darkOf(context);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Semantics(
          header: true,
          child: HcWholeText(
            title,
            style: HiCoachText.title1.copyWith(color: dark ? c.paper : c.ink),
          ),
        ),
        if (about case final about?)
          HcWholeWords(
            about,
            style: HiCoachText.label.copyWith(
              color: dark ? c.greyOnDark : c.grey,
            ),
          ),
      ],
    );
    // With large text what is at the right goes under the title.
    final content = switch (trailing) {
      null => words,
      final trailing when HcLayout.largeTextOf(context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [words, trailing],
      ),
      final trailing => Row(
        children: [
          Expanded(child: words),
          trailing,
        ],
      ),
    };
    if (dark) {
      return SizedBox(
        width: double.infinity,
        child: HcInkBand(
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space20,
            vertical: HiCoachShape.space16,
          ),
          child: content,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space32,
        HiCoachShape.space20,
        0,
      ),
      child: SizedBox(width: double.infinity, child: content),
    );
  }
}

/// A word to tap in a page's top, as Skip and Done.
class HcBandButton extends StatelessWidget {
  const HcBandButton(
    this.label, {
    super.key,
    this.icon,
    this.semanticsLabel,
    required this.onPressed,
  });

  final String label;
  final IconData? icon;

  /// What a screen reader says, where [label] alone is too short.
  final String? semanticsLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = HcPageBand.darkOf(context);
    return TextButton.icon(
      onPressed: onPressed,
      icon: icon == null ? null : Icon(icon, size: 20),
      style: TextButton.styleFrom(
        foregroundColor: dark ? c.emerald400 : c.emerald700,
        disabledForegroundColor: dark ? c.greyOnDark : c.grey,
      ).copyWith(side: hcButtonSide(c, onDark: dark)),
      label: HcLayout.largeTextOf(context)
          ? HcWholeWords(label, semanticsLabel: semanticsLabel)
          : Text(label, semanticsLabel: semanticsLabel, softWrap: false),
    );
  }
}

/// A coach's page opened from another: the [band], then [children], which
/// scroll away together, and [footer] (the page's main button) fixed at the
/// bottom while there is room ([HcPageFoot]). [fill] takes the rest of the page
/// instead of [children] while there is nothing to list yet.
class HcInnerPage extends StatelessWidget {
  const HcInnerPage({
    super.key,
    required this.band,
    this.children = const [],
    this.spacing = 0,
    this.fill,
    this.footer,
    this.onRefresh,
  });

  final HcPageBand band;
  final List<Widget> children;
  final double spacing;
  final Widget? fill;
  final Widget? footer;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final footer = switch (this.footer) {
      final footer? => Padding(
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space16,
        ),
        child: FocusTraversalGroup(
          child: SizedBox(width: double.infinity, child: footer),
        ),
      ),
      null => null,
    };
    return Scaffold(
      backgroundColor: c.paper2,
      body: Column(
        children: [
          const HcClockStrip(),
          Expanded(
            child: SafeArea(
              top: false,
              child: HcPageFoot(
                // Tab goes through the page before the button under it, also
                // when the page is longer than the window.
                page: (end) => FocusTraversalGroup(child: _page(c, end)),
                foot: footer,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _page(HiCoachColors c, Widget? end) {
    final onRefresh = this.onRefresh;
    final page = CustomScrollView(
      physics: onRefresh == null ? null : const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(child: band),
        if (fill case final fill?)
          SliverFillRemaining(hasScrollBody: false, child: Center(child: fill))
        else
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                HiCoachShape.space20,
                HiCoachShape.space20,
                HiCoachShape.space20,
                HiCoachShape.space32,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: spacing,
                children: inReadingOrder(children),
              ),
            ),
          ),
        if (end != null) SliverToBoxAdapter(child: end),
      ],
    );
    if (onRefresh == null) return page;
    return RefreshIndicator(
      color: c.emerald700,
      backgroundColor: c.paper,
      onRefresh: onRefresh,
      child: page,
    );
  }
}
