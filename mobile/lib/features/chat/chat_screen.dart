import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/session_controller.dart';
import '../../core/models/line_names.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/not_loaded.dart';
import '../../core/widgets/typed_text.dart';
import '../lesson/series_scope_sheet.dart' show showLessonSheet;
import 'chat_controller.dart';
import 'chat_models.dart';
import 'chat_parts.dart';

/// What was typed in each chat and not sent, by the chat's id, for when the
/// coach comes back to it. Gone once the app closes or somebody else signs in;
/// a browser asks before a refresh takes it.
class _HalfTyped {
  final _words = <String, String>{};
  bool _over = false;

  String? operator [](String chat) => _words[chat];

  void operator []=(String chat, String words) {
    // An open chat closes after the sign-out that ended these.
    if (_over) return;
    words.trim().isEmpty ? _words.remove(chat) : _words[chat] = words;
    TypedText.askBeforeRefresh(this, unsaved: _words.isNotEmpty);
  }

  void end() {
    _over = true;
    TypedText.askBeforeRefresh(this, unsaved: false);
  }
}

final _halfTypedProvider = Provider((ref) {
  ref.watch(
    sessionControllerProvider.select((s) => s is SignedIn ? s.user.id : null),
  );
  final halfTyped = _HalfTyped();
  ref.onDispose(halfTyped.end);
  return halfTyped;
});

/// What the "+" beside the box offers.
enum _Add { lesson, bookingPage, whatsapp }

/// One chat (docs/requirements.md, "Chat, 8 Dec 2026"): the messages, the
/// oldest at the top, and the box to write in. Text and cards only: the "+"
/// beside the box sends a lesson or the booking page as a card, and opens the
/// other person's WhatsApp chat for photos and videos. "Seen" sits under the
/// coach's last message once the other person has read it. The menu at the
/// top reports the chat to HiCoach and blocks the other person; in a blocked
/// chat a notice takes the box's place. The parts are shared with the
/// student's chat (chat_parts.dart).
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
  late final _HalfTyped _halfTyped;
  late final _text = TextEditingController(
    text: widget.draft ?? _halfTyped[widget.id],
  );
  bool _sending = false;
  bool _loadingEarlier = false;
  String? _error;

  /// A message whose answer was lost on the way.
  ChatSending? _unsure;

  late final _provider = chatThreadProvider(widget.id);

  @override
  void initState() {
    super.initState();
    _halfTyped = ref.read(_halfTypedProvider);
    _text.addListener(_keep);
  }

  /// Words the chat opened with come back with the page (`_draft`), so they
  /// aren't lost by a refresh until they are changed.
  void _keep() =>
      _halfTyped[widget.id] = _text.text == widget.draft ? '' : _text.text;

  @override
  void dispose() {
    // One on its way may arrive: kept, it could be sent twice.
    _halfTyped[widget.id] = _sending ? '' : _text.text;
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_text.text.trim().isEmpty || _sending) return;
    final sending = ChatSending(_text, _shown);
    setState(() {
      _sending = true;
      _error = null;
      _unsure = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final chat = ref.read(_provider.notifier);
    try {
      await keepUntilDone(context, _provider, () => chat.send(sending.text));
      if (!mounted) return;
      sending.clear();
      // The message showing up in the chat isn't read out by itself.
      SemanticsService.sendAnnouncement(
        View.of(context),
        'Sent',
        TextDirection.ltr,
      );
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _error = refusalMessage(e));
      // No answer, or a broken one: the message may be in the chat already, or
      // show up when the connection is back.
      if (e is ApiError && (e.status == 0 || e.status >= 500)) {
        _unsure = sending;
        _checkUnsure();
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  List<ChatMessage> get _shown =>
      ref.read(_provider).value?.messages ?? const [];

  /// A message that was sent although its answer never came leaves the box,
  /// so it isn't sent twice.
  void _checkUnsure() {
    final unsure = _unsure;
    if (unsure == null || !unsure.landedIn(_shown)) return;
    unsure.clear();
    setState(() {
      _unsure = null;
      _error = null;
    });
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

  /// Runs something the API may refuse, showing its reason above the box, or
  /// over the page a coach who has left the chat is on.
  Future<void> _try(Future<void> Function() action) async {
    setState(() => _error = null);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await keepUntilDone(context, _provider, action);
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _error = refusalMessage(e));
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
    final picked = await showLessonSheet<ChatMenu>(
      context,
      (_) => ChatMenuSheet(
        firstName: thread.firstName,
        blockedByMe: thread.blocked == ChatBlock.byYou,
        canBlock: thread.canBlock,
      ),
    );
    if (!mounted) return;
    switch (picked) {
      case ChatMenu.report:
        final notice = await showLessonSheet<String>(
          context,
          (_) => ChatReportSheet(
            onSend: (reason) async {
              await chat.report(reason);
              return "Sent to HiCoach. We'll look at this chat.";
            },
          ),
        );
        if (notice != null) _say(notice);
      case ChatMenu.block:
        final sure = await showLessonSheet<bool>(
          context,
          (_) => ChatBlockSheet(name: thread.firstName),
        );
        if (sure ?? false) await _try(() => chat.setBlocked(true));
      case ChatMenu.unblock:
        await _try(() => chat.setBlocked(false));
      case null:
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(chatThreadProvider(widget.id));
    ref.listen(_provider, (_, _) => _checkUnsure());
    final thread = state.value;
    final signedOut =
        state.error is ApiError && (state.error! as ApiError).status == 401;

    final Widget body;
    if (thread != null) {
      body = ChatMessageList(
        other: thread.firstName,
        messages: thread.messages,
        hasEarlier: thread.earlier != null,
        loadingEarlier: _loadingEarlier,
        onEarlier: _earlier,
        emptyLine: thread.blocked == null
            ? 'No messages yet. Say hello to ${thread.firstName}.'
            : 'No messages yet.',
        card: (card, saidBy) => ChatCardView(
          key: card.lessonId == null
              ? null
              : ValueKey('chat-card-${card.lessonId}'),
          card: card,
          saidBy: saidBy,
          onTap: switch (card.lessonId) {
            null => null,
            final lessonId => () => context.push(Routes.lesson(lessonId)),
          },
        ),
      );
    } else if (state.hasError && !signedOut) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(HiCoachShape.margin),
          child: HcNotLoaded(
            error: state.error,
            failed: "Couldn't load this chat.",
            onRetry: () => ref.invalidate(chatThreadProvider(widget.id)),
            wayOnLabel: 'Go to your messages',
            wayOn: Routes.messages,
          ),
        ),
      );
    } else {
      body = Center(child: CircularProgressIndicator(color: c.emerald700));
    }

    return Scaffold(
      backgroundColor: c.paper2,
      body: SafeArea(
        // The header reaches under the clock itself.
        top: false,
        child: Column(
          children: [
            ChatHeader(
              name: thread?.name,
              photoUrl: null,
              line: thread?.line,
              onBack: _back,
              onMenu: thread == null ? null : () => _menu(thread),
            ),
            Expanded(child: body),
            if (thread != null && thread.blocked != null)
              ChatBlockedNotice(
                line:
                    thread.blockedLine ??
                    (thread.blocked == ChatBlock.byYou
                        ? 'You blocked ${thread.firstName}. Neither of you '
                              'can send messages here.'
                        : "You can't send messages in this chat."),
                canUnblock: thread.blocked == ChatBlock.byYou,
                error: _error,
                onUnblock: () => _try(
                  () => ref
                      .read(chatThreadProvider(widget.id).notifier)
                      .setBlocked(false),
                ),
              )
            else if (thread != null)
              ChatComposer(
                side: ChatSide.coach,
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
    return ChatSheet(
      title: 'Send to $first',
      children: [
        HcList(
          children: [
            HcListRow(
              key: const ValueKey('add-lesson'),
              icon: Symbols.calendar_today_rounded,
              title: 'A lesson',
              sub: '${sentenceCase(first)} confirms it from the chat',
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
                  : "${sentenceCase(first)} hasn't added a WhatsApp number yet",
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
