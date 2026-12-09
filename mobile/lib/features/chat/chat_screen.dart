import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/pressable.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import 'chat_controller.dart';
import 'chat_models.dart';

/// The longest message the API takes.
const chatMessageMaxLength = 2000;

/// What the "+" beside the box offers.
enum _Add { lesson, bookingPage, whatsapp }

/// What the menu at the top offers.
enum _Menu { report, block, unblock }

/// One chat (docs/requirements.md, "Chat, 8 Dec 2026"): the messages, the
/// oldest at the top, and the box to write in. Text and cards only: the "+"
/// beside the box sends a lesson or the booking page as a card, and opens the
/// other person's WhatsApp chat for photos and videos. "Seen" sits under the
/// coach's last message once the other person has read it. The menu at the
/// top reports the chat to HiCoach and blocks the other person; in a blocked
/// chat a notice takes the box's place.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.id, this.draft});

  final String id;

  /// Words already in the message box when the chat opens, such as the
  /// question about the court after rain. Nothing is sent until the coach
  /// sends it.
  final String? draft;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  late final _text = TextEditingController(text: widget.draft);
  bool _sending = false;
  bool _loadingEarlier = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref.read(chatThreadProvider(widget.id).notifier).send(text);
      if (mounted) _text.clear();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FormatException {
      if (mounted) {
        setState(
          () =>
              _error = 'The server sent something the app does not understand.',
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _earlier() async {
    setState(() => _loadingEarlier = true);
    try {
      await ref.read(chatThreadProvider(widget.id).notifier).loadEarlier();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FormatException {
      // The next try may read; nothing to show.
    } finally {
      if (mounted) setState(() => _loadingEarlier = false);
    }
  }

  void _back() =>
      context.canPop() ? context.pop() : context.go(Routes.messages);

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Runs something the API may refuse, showing its reason above the box.
  Future<void> _try(Future<void> Function() action) async {
    setState(() => _error = null);
    try {
      await action();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FormatException {
      if (mounted) {
        setState(
          () =>
              _error = 'The server sent something the app does not understand.',
        );
      }
    }
  }

  Future<void> _add(ChatThread thread) async {
    final sharing = ref.read(sharingProvider);
    final chat = ref.read(chatThreadProvider(widget.id).notifier);
    final picked = await showLessonSheet<_Add>(
      context,
      (_) => _AddSheet(thread: thread),
    );
    if (!mounted) return;
    switch (picked) {
      case _Add.lesson:
        unawaited(context.push(Routes.chatLesson(widget.id)));
      case _Add.bookingPage:
        await _try(chat.sendBookingPage);
      case _Add.whatsapp:
        final url = thread.whatsappUrl;
        if (url != null && !await sharing.open(Uri.parse(url))) {
          _say("WhatsApp couldn't be opened.");
        }
      case null:
    }
  }

  Future<void> _menu(ChatThread thread) async {
    final chat = ref.read(chatThreadProvider(widget.id).notifier);
    final picked = await showLessonSheet<_Menu>(
      context,
      (_) => _MenuSheet(thread: thread),
    );
    if (!mounted) return;
    switch (picked) {
      case _Menu.report:
        final sent = await showLessonSheet<bool>(
          context,
          (_) => _ReportSheet(onSend: chat.report),
        );
        if (sent ?? false) _say("Sent to HiCoach. We'll look at this chat.");
      case _Menu.block:
        final sure = await showLessonSheet<bool>(
          context,
          (_) => _BlockSheet(name: thread.firstName),
        );
        if (sure ?? false) await _try(() => chat.setBlocked(true));
      case _Menu.unblock:
        await _try(() => chat.setBlocked(false));
      case null:
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(chatThreadProvider(widget.id));
    final thread = state.value;
    final signedOut =
        state.error is ApiError && (state.error! as ApiError).status == 401;

    final Widget body;
    if (thread != null) {
      body = _Messages(
        thread: thread,
        loadingEarlier: _loadingEarlier,
        onEarlier: _earlier,
      );
    } else if (state.hasError && !signedOut) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "Couldn't load this chat.",
              style: HiCoachText.bodyStrong.copyWith(color: c.ink),
            ),
            const SizedBox(height: HiCoachShape.space16),
            OutlinedButton(
              onPressed: () => ref.invalidate(chatThreadProvider(widget.id)),
              child: const Text('Try again'),
            ),
          ],
        ),
      );
    } else {
      body = Center(child: CircularProgressIndicator(color: c.emerald500));
    }

    return Scaffold(
      backgroundColor: c.paper2,
      body: SafeArea(
        child: Column(
          children: [
            _Header(
              name: thread?.name,
              line: thread?.line,
              onBack: _back,
              onMenu: thread == null ? null : () => _menu(thread),
            ),
            Divider(color: c.line),
            Expanded(child: body),
            if (thread != null && thread.blocked != null)
              _BlockedNotice(
                thread: thread,
                error: _error,
                onUnblock: () => _try(
                  () => ref
                      .read(chatThreadProvider(widget.id).notifier)
                      .setBlocked(false),
                ),
              )
            else if (thread != null)
              _Composer(
                controller: _text,
                sending: _sending,
                error: _error,
                onSend: _send,
                onChanged: () => setState(() {}),
                onAdd: () => _add(thread),
              ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.name,
    required this.line,
    required this.onBack,
    required this.onMenu,
  });

  final String? name;
  final String? line;
  final VoidCallback onBack;

  /// Null until the chat has loaded.
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      color: c.paper,
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space8,
        HiCoachShape.space4,
        HiCoachShape.space16,
        HiCoachShape.space8,
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            onPressed: onBack,
            icon: Icon(Symbols.chevron_left_rounded, color: c.ink),
          ),
          if (name != null) ...[
            HcAvatar(name: name, photoUrl: null),
            const SizedBox(width: HiCoachShape.space12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      name!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                    ),
                  ),
                  if (line != null)
                    Text(
                      line!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: HiCoachText.caption.copyWith(color: c.grey),
                    ),
                ],
              ),
            ),
            if (onMenu != null)
              IconButton(
                key: const ValueKey('chat-menu'),
                tooltip: 'Report or block',
                onPressed: onMenu,
                icon: Icon(Symbols.more_horiz_rounded, color: c.ink),
              ),
          ],
        ],
      ),
    );
  }
}

class _Messages extends StatelessWidget {
  const _Messages({
    required this.thread,
    required this.loadingEarlier,
    required this.onEarlier,
  });

  final ChatThread thread;
  final bool loadingEarlier;
  final VoidCallback onEarlier;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (thread.messages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(HiCoachShape.margin),
          child: Text(
            'No messages yet. Say hello to '
            '${thread.name.split(' ').first}.',
            textAlign: TextAlign.center,
            style: HiCoachText.bodyText.copyWith(color: c.grey),
          ),
        ),
      );
    }
    String? lastMine;
    for (final m in thread.messages) {
      if (m.mine) lastMine = m.id;
    }
    return LayoutBuilder(
      builder: (context, box) {
        // Oldest first; the list is drawn from the bottom, so it starts at
        // the latest message.
        final items = <Widget>[
          if (thread.earlier != null)
            Center(
              child: TextButton(
                onPressed: loadingEarlier ? null : onEarlier,
                child: const Text('Earlier messages'),
              ),
            ),
        ];
        String? day;
        for (final m in thread.messages) {
          if (m.day != day) {
            day = m.day;
            items.add(_DayLabel(day: m.day));
          }
          items.add(
            _Bubble(
              message: m,
              seen: m.seen && m.id == lastMine,
              maxWidth: box.maxWidth * 0.78,
            ),
          );
        }
        return ListView(
          reverse: true,
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space16,
            vertical: HiCoachShape.space12,
          ),
          children: items.reversed.toList(),
        );
      },
    );
  }
}

class _DayLabel extends StatelessWidget {
  const _DayLabel({required this.day});

  final String day;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: HiCoachShape.space12),
    child: Center(
      child: Text(
        day,
        style: HiCoachText.caption.copyWith(color: context.colors.grey),
      ),
    ),
  );
}

/// One message: the coach's on the right on Emerald 100, the other person's
/// on the left on Paper, HiCoach's on the left with its name. The time sits
/// under it, with "Seen" when [seen].
class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.message,
    required this.seen,
    required this.maxWidth,
  });

  final ChatMessage message;
  final bool seen;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final mine = message.mine;
    return Padding(
      padding: const EdgeInsets.only(bottom: HiCoachShape.space8),
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Column(
            crossAxisAlignment: mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              if (message.card != null)
                _Card(card: message.card!)
              else
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: HiCoachShape.space12,
                    vertical: HiCoachShape.space8,
                  ),
                  decoration: BoxDecoration(
                    color: mine ? c.emerald100 : c.paper,
                    border: mine ? null : Border.all(color: c.line),
                    borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (message.from != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            message.from!,
                            style: HiCoachText.caption.copyWith(
                              color: c.emerald800,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      Text(
                        message.text,
                        style: HiCoachText.bodyText.copyWith(color: c.ink),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 2),
              Text(
                seen ? '${message.time} · Seen' : message.time,
                style: HiCoachText.caption.copyWith(color: c.grey),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.sending,
    required this.error,
    required this.onSend,
    required this.onChanged,
    required this.onAdd,
  });

  final TextEditingController controller;
  final bool sending;
  final String? error;
  final VoidCallback onSend;
  final VoidCallback onChanged;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final canSend = !sending && controller.text.trim().isNotEmpty;
    return Container(
      decoration: BoxDecoration(
        color: c.paper,
        border: Border(top: BorderSide(color: c.line)),
      ),
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space8,
        HiCoachShape.space8,
        HiCoachShape.space12,
        HiCoachShape.space8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                HiCoachShape.space8,
                0,
                0,
                HiCoachShape.space8,
              ),
              child: Text(
                error!,
                style: HiCoachText.caption.copyWith(
                  color: c.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                key: const ValueKey('chat-add'),
                tooltip: 'Send a lesson, your booking page, a photo or a video',
                onPressed: onAdd,
                icon: Icon(Symbols.add_circle_rounded, color: c.ink),
              ),
              Expanded(
                child: TextField(
                  key: const ValueKey('chat-text'),
                  controller: controller,
                  minLines: 1,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  inputFormatters: [
                    LengthLimitingTextInputFormatter(chatMessageMaxLength),
                  ],
                  style: HiCoachText.bodyText.copyWith(color: c.ink),
                  cursorColor: c.emerald700,
                  onChanged: (_) => onChanged(),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'Message',
                  ),
                ),
              ),
              const SizedBox(width: HiCoachShape.space8),
              IconButton(
                key: const ValueKey('chat-send'),
                tooltip: 'Send',
                onPressed: canSend ? onSend : null,
                style: IconButton.styleFrom(
                  backgroundColor: c.emerald700,
                  foregroundColor: c.paper,
                  disabledBackgroundColor: c.line,
                  disabledForegroundColor: c.grey,
                ),
                icon: const Icon(Symbols.arrow_upward_rounded),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A card in the chat: a lesson to confirm, or the coach's booking page. A
/// lesson card opens its lesson.
class _Card extends StatelessWidget {
  const _Card({required this.card});

  final ChatCard card;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lessonId = card.lessonId;
    final statusColor = switch (card.status) {
      'confirmed' => c.emerald800,
      'closed' => c.grey,
      _ => c.ink,
    };
    Widget box(bool pressed) => Container(
      padding: const EdgeInsets.all(HiCoachShape.space12),
      decoration: BoxDecoration(
        color: pressed ? c.emerald50 : c.paper,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            card.lesson ? Symbols.calendar_today_rounded : Symbols.link_rounded,
            size: 20,
            color: c.emerald700,
          ),
          const SizedBox(width: HiCoachShape.space8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  card.title,
                  style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                ),
                for (final line in card.lines)
                  Text(line, style: HiCoachText.label.copyWith(color: c.grey)),
                if (card.statusLine != null)
                  Padding(
                    padding: const EdgeInsets.only(top: HiCoachShape.space4),
                    child: Text(
                      card.statusLine!,
                      style: HiCoachText.caption.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (lessonId != null) ...[
            const SizedBox(width: HiCoachShape.space8),
            Icon(Symbols.chevron_right_rounded, size: 20, color: c.grey),
          ],
        ],
      ),
    );
    if (lessonId == null) return box(false);
    return HcPressable(
      key: ValueKey('chat-card-$lessonId'),
      onTap: () => context.push(Routes.lesson(lessonId)),
      builder: (context, pressed) =>
          Semantics(button: true, container: true, child: box(pressed)),
    );
  }
}

/// In a blocked chat, in place of the box to write in.
class _BlockedNotice extends StatelessWidget {
  const _BlockedNotice({
    required this.thread,
    required this.error,
    required this.onUnblock,
  });

  final ChatThread thread;
  final String? error;
  final VoidCallback onUnblock;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final mine = thread.blocked == ChatBlock.byYou;
    return Container(
      decoration: BoxDecoration(
        color: c.paper,
        border: Border(top: BorderSide(color: c.line)),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: HiCoachShape.space16,
        vertical: HiCoachShape.space12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: HiCoachShape.space8),
              child: Text(
                error!,
                style: HiCoachText.caption.copyWith(
                  color: c.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: Text(
                  mine
                      ? 'You blocked ${thread.firstName}. Neither of you can '
                            'send messages here.'
                      : "You can't send messages in this chat.",
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
              ),
              if (mine)
                TextButton(
                  key: const ValueKey('chat-unblock'),
                  onPressed: onUnblock,
                  child: const Text('Unblock'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A sheet's frame: the grabber, a heading, then [children].
class _Sheet extends StatelessWidget {
  const _Sheet({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space8,
        HiCoachShape.space20,
        HiCoachShape.space24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space16,
        children: [
          const SheetGrabber(),
          Semantics(
            header: true,
            child: Text(
              title,
              style: HiCoachText.title2.copyWith(color: context.colors.ink),
            ),
          ),
          ...children,
        ],
      ),
    ),
  );
}

/// The "+": a lesson or the booking page as a card, or the other person's
/// WhatsApp chat for photos and videos, which the chat doesn't carry (to keep
/// HiCoach's cost low).
class _AddSheet extends StatelessWidget {
  const _AddSheet({required this.thread});

  final ChatThread thread;

  @override
  Widget build(BuildContext context) {
    final first = thread.firstName;
    final whatsapp = thread.whatsappUrl != null;
    return _Sheet(
      title: 'Send to $first',
      children: [
        HcList(
          children: [
            HcListRow(
              key: const ValueKey('add-lesson'),
              icon: Symbols.calendar_today_rounded,
              title: 'A lesson',
              sub: '$first confirms it from the chat',
              onTap: () => Navigator.of(context).pop(_Add.lesson),
            ),
            HcListRow(
              key: const ValueKey('add-booking-page'),
              icon: Symbols.link_rounded,
              title: 'My booking page',
              sub: 'A card that opens it',
              onTap: () => Navigator.of(context).pop(_Add.bookingPage),
            ),
            HcListRow(
              key: const ValueKey('add-whatsapp'),
              icon: Symbols.photo_library_rounded,
              title: 'A photo or video on WhatsApp',
              sub: whatsapp
                  ? "Opens $first's WhatsApp chat: chat here is for messages"
                  : "$first hasn't added a WhatsApp number yet",
              onTap: whatsapp
                  ? () => Navigator.of(context).pop(_Add.whatsapp)
                  : null,
            ),
          ],
        ),
      ],
    );
  }
}

/// The menu at the top: report the chat, or block the other person.
class _MenuSheet extends StatelessWidget {
  const _MenuSheet({required this.thread});

  final ChatThread thread;

  @override
  Widget build(BuildContext context) {
    final first = thread.firstName;
    final blockedByMe = thread.blocked == ChatBlock.byYou;
    return _Sheet(
      title: 'Chat with $first',
      children: [
        HcList(
          children: [
            HcListRow(
              key: const ValueKey('menu-report'),
              icon: Symbols.flag_rounded,
              title: 'Report this chat',
              sub: 'Send it to HiCoach to look at',
              onTap: () => Navigator.of(context).pop(_Menu.report),
            ),
            if (blockedByMe)
              HcListRow(
                key: const ValueKey('menu-unblock'),
                icon: Symbols.block_rounded,
                title: 'Unblock $first',
                sub: 'You can both send messages again',
                onTap: () => Navigator.of(context).pop(_Menu.unblock),
              )
            else
              HcListRow(
                key: const ValueKey('menu-block'),
                icon: Symbols.block_rounded,
                title: 'Block $first',
                sub: 'Stop messages in this chat',
                onTap: () => Navigator.of(context).pop(_Menu.block),
              ),
          ],
        ),
      ],
    );
  }
}

/// "Block Lisa?": what it does, and a second tap to do it.
class _BlockSheet extends StatelessWidget {
  const _BlockSheet({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return _Sheet(
      title: 'Block $name?',
      children: [
        Text(
          'Neither of you will be able to send messages in this chat until '
          'you unblock. Lessons already booked stay as they are.',
          style: HiCoachText.bodyText.copyWith(color: c.grey),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: c.danger),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text('Block $name'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(
            'Go back',
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
        ),
      ],
    );
  }
}

/// "Report this chat": what happened, sent to HiCoach with the chat. Pops
/// true once it is sent.
class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.onSend});

  final Future<void> Function(String reason) onSend;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final _reason = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final reason = _reason.text.trim();
    if (reason.isEmpty) {
      setState(() => _error = 'Say what happened.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.onSend(reason);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FormatException {
      if (mounted) {
        setState(
          () =>
              _error = 'The server sent something the app does not understand.',
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return _Sheet(
      title: 'Report this chat',
      children: [
        Text(
          "HiCoach reads the chat and what you write here. The other person "
          "isn't told.",
          style: HiCoachText.bodyText.copyWith(color: c.grey),
        ),
        HcTextField(
          label: 'What happened?',
          controller: _reason,
          maxLength: 500,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
        ),
        if (_error != null)
          Text(_error!, style: HiCoachText.label.copyWith(color: c.danger)),
        FilledButton(
          onPressed: _sending ? null : _send,
          child: Text(_sending ? 'Sending…' : 'Send to HiCoach'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(
            'Go back',
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
        ),
      ],
    );
  }
}
