import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/tab_bar.dart';
import 'chat_controller.dart';
import 'chat_models.dart';

/// The Messages tab (docs/requirements.md, "Chat, 8 Dec 2026"): the coach's
/// chats, the latest first, each with its last message and unread count.
class MessagesScreen extends ConsumerWidget {
  const MessagesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final state = ref.watch(chatListProvider);
    final list = state.value;
    final signedOut =
        state.error is ApiError && (state.error! as ApiError).status == 401;

    final Widget body;
    if (list != null) {
      body = _Chats(list: list);
    } else if (state.hasError && !signedOut) {
      body = _Failed(onRetry: () => ref.invalidate(chatListProvider));
    } else {
      body = Center(child: CircularProgressIndicator(color: c.emerald500));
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
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    HiCoachShape.space20,
                    HiCoachShape.space16,
                    HiCoachShape.space12,
                    HiCoachShape.space8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            'Messages',
                            style: HiCoachText.title1.copyWith(color: c.ink),
                          ),
                        ),
                      ),
                      TextButton.icon(
                        key: const ValueKey('messages-new'),
                        onPressed: () => context.push(Routes.newChat),
                        icon: const Icon(Symbols.edit_rounded, size: 20),
                        label: const Text('New message'),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    color: c.emerald700,
                    backgroundColor: c.paper,
                    onRefresh: () => ref.refresh(chatListProvider.future),
                    child: body,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: HcTabBar(
        currentIndex: HcTabBar.messagesIndex,
        requestsWaiting: ref.watch(requestsWaitingProvider),
        unreadMessages: ref.watch(unreadMessagesProvider),
        onSelected: (i) => context.go(Routes.forTab(i)),
      ),
    );
  }
}

class _Chats extends ConsumerStatefulWidget {
  const _Chats({required this.list});

  final ChatList list;

  @override
  ConsumerState<_Chats> createState() => _ChatsState();
}

class _ChatsState extends ConsumerState<_Chats> {
  bool _loadingMore = false;

  Future<void> _more() async {
    setState(() => _loadingMore = true);
    try {
      await ref.read(chatListProvider.notifier).loadMore();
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

  @override
  Widget build(BuildContext context) {
    final list = widget.list;
    const padding = EdgeInsets.fromLTRB(
      HiCoachShape.space20,
      HiCoachShape.space8,
      HiCoachShape.space20,
      HiCoachShape.space32,
    );
    if (list.chats.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: padding,
        children: [
          HcEmptyStateCard(
            title: 'No messages yet',
            text:
                'Write to a student here, or tap Message on one of '
                'their lessons.',
            actionLabel: 'New message',
            onAction: () => context.push(Routes.newChat),
          ),
        ],
      );
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding,
      children: [
        HcList(children: [for (final chat in list.chats) _ChatRow(chat: chat)]),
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

/// One chat: who, the last message on one line, when, and the unread count.
class _ChatRow extends StatelessWidget {
  const _ChatRow({required this.chat});

  final ChatPreview chat;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final unread = chat.unread > 0;
    return HcPressable(
      key: ValueKey('chat-${chat.id}'),
      onTap: () => context.push(Routes.chat(chat.id)),
      builder: (context, pressed) => Semantics(
        container: true,
        button: true,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space16,
            vertical: HiCoachShape.space12,
          ),
          color: pressed ? c.emerald50 : c.paper,
          child: Row(
            children: [
              HcAvatar(name: chat.name, photoUrl: null),
              const SizedBox(width: HiCoachShape.space12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            chat.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: HiCoachText.bodyStrong.copyWith(
                              color: c.ink,
                            ),
                          ),
                        ),
                        const SizedBox(width: HiCoachShape.space8),
                        Text(
                          chat.lastWhen,
                          style: HiCoachText.caption.copyWith(
                            color: unread ? c.emerald800 : c.grey,
                          ),
                        ),
                      ],
                    ),
                    if (chat.line != null)
                      Text(
                        chat.line!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: HiCoachText.caption.copyWith(color: c.grey),
                      ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            chat.preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: HiCoachText.label.copyWith(
                              color: unread ? c.ink : c.grey,
                              fontWeight: unread ? FontWeight.w600 : null,
                            ),
                          ),
                        ),
                        if (unread) ...[
                          const SizedBox(width: HiCoachShape.space8),
                          _UnreadCount(count: chat.unread),
                        ],
                      ],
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

class _UnreadCount extends StatelessWidget {
  const _UnreadCount({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      label: '$count unread',
      child: ExcludeSemantics(
        child: Container(
          constraints: const BoxConstraints(minWidth: 22),
          height: 22,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.emerald700,
            borderRadius: BorderRadius.circular(HiCoachShape.radiusPill),
          ),
          child: Text(
            count > 99 ? '99+' : '$count',
            style: HiCoachText.badge.copyWith(color: c.paper),
          ),
        ),
      ),
    );
  }
}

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
          "Couldn't load your messages.",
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
