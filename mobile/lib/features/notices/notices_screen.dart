import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/push_opening.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/whole_text.dart';
import 'notices.dart';

/// "Notifications" (slice 8, piece 12; spec, "Slice 8's choices", the list
/// of notices): the login's notices of the last 90 days, newest first, both
/// sides together. A row opens its address as a tapped push does (switching
/// side first when it is the other's) and is marked read. Opened from the
/// bell on either Home; it works in the browser too, as it needs no push.
class NoticesScreen extends ConsumerWidget {
  const NoticesScreen({super.key, required this.back});

  /// Where Back goes when there is nothing to pop: this side's Home.
  final String back;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final state = ref.watch(noticesProvider);
    final list = state.value;
    final signedOut =
        state.error is ApiError && (state.error! as ApiError).status == 401;

    final Widget body;
    if (list != null) {
      body = _Notices(list: list);
    } else if (state.hasError && !signedOut) {
      body = _Failed(onRetry: () => ref.invalidate(noticesProvider));
    } else {
      body = Center(
        child: CircularProgressIndicator(
          color: c.emerald700,
          semanticsLabel: 'Loading notifications',
        ),
      );
    }

    return Scaffold(
      backgroundColor: c.paper2,
      body: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            // On a computer the list keeps a readable width.
            constraints: BoxConstraints(
              maxWidth: HcLayout.wideOf(context) ? 720 : double.infinity,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    HiCoachShape.space8,
                    HiCoachShape.space4,
                    HiCoachShape.space20,
                    HiCoachShape.space8,
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Back',
                        onPressed: () =>
                            context.canPop() ? context.pop() : context.go(back),
                        icon: Icon(Symbols.chevron_left_rounded, color: c.ink),
                      ),
                      const SizedBox(width: HiCoachShape.space4),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: HcWholeText(
                            'Notifications',
                            style: HiCoachText.title1.copyWith(color: c.ink),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    color: c.emerald700,
                    backgroundColor: c.paper,
                    onRefresh: () => ref.refresh(noticesProvider.future),
                    child: body,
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

const _padding = EdgeInsets.fromLTRB(
  HiCoachShape.space20,
  HiCoachShape.space8,
  HiCoachShape.space20,
  HiCoachShape.space32,
);

class _Notices extends ConsumerStatefulWidget {
  const _Notices({required this.list});

  final NoticeList list;

  @override
  ConsumerState<_Notices> createState() => _NoticesState();
}

class _NoticesState extends ConsumerState<_Notices> {
  bool _loadingMore = false;

  Future<void> _more() async {
    setState(() => _loadingMore = true);
    try {
      await ref.read(noticesProvider.notifier).loadMore();
    } on ApiError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
    } on FormatException {
      // The next try may read; nothing to show.
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _open(Notice notice) {
    ref.read(noticesProvider.notifier).markRead(notice);
    ref.read(pushOpeningProvider).openAddress(notice.address);
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.list;
    if (list.notices.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: _padding,
        children: const [
          HcEmptyStateCard(
            key: ValueKey('notices-empty'),
            title: 'No notifications in the last 90 days',
            text:
                'Changes to your lessons, and anything waiting for your '
                'answer, show here.',
          ),
        ],
      );
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: _padding,
      children: [
        HcList(
          children: [
            for (final notice in list.notices)
              _NoticeRow(
                key: ValueKey('notice-${notice.id}'),
                notice: notice,
                onTap: () => _open(notice),
              ),
          ],
        ),
        if (list.nextPage != null) ...[
          const SizedBox(height: HiCoachShape.space12),
          OutlinedButton(
            onPressed: _loadingMore ? null : _more,
            child: const Text('Show more'),
          ),
        ],
      ],
    );
  }
}

/// A notice: its title, when, and its words. Unread shows as a dot before
/// the title, a heavier title and "Unread" to screen readers, not by colour
/// alone.
class _NoticeRow extends StatelessWidget {
  const _NoticeRow({super.key, required this.notice, required this.onTap});

  final Notice notice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final unread = !notice.read;
    return HcPressable(
      onTap: onTap,
      tapInBuilder: true,
      builder: (context, pressed) => Semantics(
        container: true,
        button: true,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.fromLTRB(
            HiCoachShape.space12,
            HiCoachShape.space12,
            HiCoachShape.space16,
            HiCoachShape.space12,
          ),
          color: pressed ? c.emerald50 : c.paper,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The dot's place is kept on read rows too, so the words line
              // up.
              SizedBox(
                width: 12,
                height: 22,
                child: unread
                    ? Semantics(
                        label: 'Unread',
                        child: Center(
                          child: Container(
                            key: const ValueKey('notice-unread-dot'),
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: c.emerald700,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: HiCoachShape.space8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            notice.title,
                            style: HiCoachText.bodyStrong.copyWith(
                              color: c.ink,
                              fontWeight: unread
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: HiCoachShape.space8),
                        Text(
                          notice.when,
                          style: HiCoachText.caption.copyWith(
                            color: unread ? c.emerald800 : c.grey,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      notice.body,
                      style: HiCoachText.label.copyWith(
                        color: unread ? c.ink : c.grey,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The list couldn't be read: what failed, with Try again. It scrolls, so
/// pulling down tries again too.
class _Failed extends StatelessWidget {
  const _Failed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(HiCoachShape.margin),
      children: [
        const SizedBox(height: HiCoachShape.space40),
        Text(
          "Couldn't load your notifications.",
          key: const ValueKey('notices-failed'),
          textAlign: TextAlign.center,
          style: HiCoachText.bodyStrong.copyWith(color: c.ink),
        ),
        const SizedBox(height: HiCoachShape.space16),
        Center(
          child: OutlinedButton(
            onPressed: onRetry,
            child: const Text('Try again'),
          ),
        ),
      ],
    );
  }
}
