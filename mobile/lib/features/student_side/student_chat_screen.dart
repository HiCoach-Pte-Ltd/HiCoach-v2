import 'package:flutter/semantics.dart' show SemanticsService;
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
import '../../core/widgets/left_early.dart';
import '../../core/widgets/not_loaded.dart';
import '../../core/widgets/page_foot.dart';
import '../../core/widgets/whole_text.dart';
import '../chat/chat_models.dart';
import '../chat/chat_parts.dart';
import '../chat/half_typed.dart';
import '../lesson/series_scope_sheet.dart' show showLessonSheet;
import 'student_chat_controller.dart';
import 'student_chat_models.dart';

/// The chat with a coach (design/student, Chat; spec, "The student's chat in
/// the app"), opened by the coach's address so it works before there is a
/// chat. The coach's name, photo and reply time; the messages by day with
/// "Seen", HiCoach's by name, and the cards; the box to write in, with the
/// coach's WhatsApp chat for photos and videos under it; and "Report or
/// block". Every sentence the API gives is shown as given. It updates by
/// itself while open. The parts are the coach's chat's (chat_parts.dart).
class StudentChatScreen extends ConsumerStatefulWidget {
  const StudentChatScreen({super.key, required this.slug});

  /// The coach's address.
  final String slug;

  @override
  ConsumerState<StudentChatScreen> createState() => _StudentChatScreenState();
}

class _StudentChatScreenState extends ConsumerState<StudentChatScreen> {
  late final HalfTyped _halfTyped;
  late final _text = TextEditingController(text: _halfTyped[widget.slug]);

  /// A message is on its way: a second tap does nothing until it lands.
  bool _sending = false;
  bool _loadingEarlier = false;

  /// A refusal, said above the box to write in.
  String? _error;

  /// A message whose answer was lost on the way.
  ChatSending? _unsure;

  StudentChatController get _chat =>
      ref.read(studentChatProvider(widget.slug).notifier);

  @override
  void initState() {
    super.initState();
    _halfTyped = ref.read(halfTypedProvider);
    _text.addListener(_keep);
  }

  void _keep() => _halfTyped[widget.slug] = _text.text;

  @override
  void dispose() {
    // One on its way may arrive: kept, it could be sent twice.
    _halfTyped[widget.slug] = _sending ? '' : _text.text;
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
    final chat = _chat;
    try {
      await keepUntilDone(
        context,
        studentChatProvider(widget.slug),
        () => chat.send(sending.text),
      );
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
      if (e is ApiError && e.status == 401) return;
      setState(() => _error = refusalMessage(e));
      // No answer, or a broken one: the message may be in the chat already, or
      // show up when the connection is back.
      if (e is ApiError && (e.status == 0 || e.status >= 500)) {
        _unsure = sending;
        _checkUnsure();
      }
      // Blocked, no number or the coach switched off meanwhile: show the chat
      // as it now stands. What was typed stays.
      if (e is ApiError && e.status == 409) await chat.reload();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  List<ChatMessage> get _shown =>
      ref.read(studentChatProvider(widget.slug)).value?.messages ?? const [];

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
      await _chat.loadEarlier();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FormatException {
      // The next try may read; nothing to show.
    } finally {
      if (mounted) setState(() => _loadingEarlier = false);
    }
  }

  void _back() =>
      context.canPop() ? context.pop() : context.go(Routes.studentMessages);

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _open(String? url, {String? failed}) async {
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri == null) return;
    final opened = await ref.read(sharingProvider).open(uri);
    if (!opened && failed != null) _say(failed);
  }

  /// The number, asked for in the app, then the chat read again.
  Future<void> _addNumber() async {
    await context.push(Routes.studentNumber);
    if (mounted) await _chat.reload();
  }

  /// Runs something the API may refuse, showing its sentence above the box.
  Future<void> _try(Future<void> Function() action) async {
    setState(() => _error = null);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await keepUntilDone(context, studentChatProvider(widget.slug), action);
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      if (e is ApiError && e.status == 401) return;
      setState(() => _error = refusalMessage(e));
    }
  }

  Future<void> _menu(StudentChat chat) async {
    final picked = await showLessonSheet<ChatMenu>(
      context,
      (_) => ChatMenuSheet(
        firstName: chat.coach.firstName,
        blockedByMe: chat.blocked == ChatBlock.byYou,
        canBlock: chat.canBlock,
      ),
    );
    if (!mounted) return;
    switch (picked) {
      case ChatMenu.report:
        final notice = await showLessonSheet<String>(
          context,
          (_) => ChatReportSheet(onSend: _chat.report),
        );
        if (notice != null) _say(notice);
      case ChatMenu.block:
        final sure = await showLessonSheet<bool>(
          context,
          (_) => ChatBlockSheet(name: chat.coach.firstName),
        );
        if (sure ?? false) await _try(() => _chat.setBlocked(true));
      case ChatMenu.unblock:
        await _try(() => _chat.setBlocked(false));
      case null:
    }
  }

  /// A lesson card opens the app's own screen for its link while it has a
  /// code, else the link on hicoach.app.
  /// Back from it, the chat is asked for again: the lesson may be answered.
  Future<void> _openLesson(ChatCard card) async {
    final code = card.code;
    if (code != null) {
      await context.push(Routes.studentLink(code));
      if (mounted) await _chat.reload();
    } else {
      _open(card.webUrl ?? card.url);
    }
  }

  /// What a card offers, as hicoach.app's chat page does: "Confirm" while a
  /// lesson is open, "See the lesson" once it is confirmed, its status line
  /// otherwise, and "Open booking page", which opens the app's booking screen.
  Widget? _cardAction(StudentChat chat, ChatCard card) {
    if (!card.lesson) {
      return OutlinedButton(
        onPressed: () => context.push(Routes.studentBook(chat.coach.slug)),
        style: OutlinedButton.styleFrom(backgroundColor: context.colors.paper),
        child: const HcWholeWords(
          'Open booking page',
          textAlign: TextAlign.center,
        ),
      );
    }
    if (card.url == null) return null;
    return switch (card.status) {
      'open' => FilledButton(
        onPressed: () => _openLesson(card),
        child: const HcWholeWords('Confirm'),
      ),
      'confirmed' => Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => _openLesson(card),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(
              horizontal: HiCoachShape.space8,
            ),
          ),
          child: const Text('See the lesson'),
        ),
      ),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final provider = studentChatProvider(widget.slug);
    final state = ref.watch(provider);
    ref.listen(provider, (_, _) => _checkUnsure());
    final chat = state.value;
    final error = state.error;
    final signedOut = error is ApiError && error.status == 401;

    final Widget Function(Widget? end) body;
    if (chat != null) {
      body = (end) => ChatMessageList(
        end: end,
        other: chat.coach.firstName,
        messages: chat.messages,
        hasEarlier: chat.earlier != null,
        loadingEarlier: _loadingEarlier,
        onEarlier: _earlier,
        emptyLine: chat.emptyLine ?? '',
        card: (card, saidBy) => ChatCardView(
          card: card,
          saidBy: saidBy,
          action: _cardAction(chat, card),
        ),
      );
    } else if (state.hasError && !signedOut) {
      body = (_) => ListView(
        padding: const EdgeInsets.all(HiCoachShape.margin),
        children: [
          const SizedBox(height: HiCoachShape.space40),
          HcNotLoaded(
            error: error,
            failed: error is ApiError && error.status >= 400
                ? error.message
                : "Couldn't load this chat.",
            onRetry: () => ref.invalidate(provider),
            wayOnLabel: 'Go to your messages',
            wayOn: Routes.studentMessages,
          ),
        ],
      );
    } else {
      body = (_) => Center(
        child: CircularProgressIndicator(
          color: c.emerald700,
          semanticsLabel: 'Loading',
        ),
      );
    }

    return Scaffold(
      backgroundColor: c.paper2,
      body: SafeArea(
        // The header reaches under the clock itself.
        top: false,
        child: LayoutBuilder(
          builder: (context, room) => Column(
            children: [
              ChatHeader(
                short: ChatHeader.shortOf(context, room),
                name: chat?.coach.name,
                photoUrl: chat?.coach.photoUrl,
                line: chat?.replyLine,
                onBack: _back,
                onBook: chat != null && chat.canBook
                    ? () => context.push(Routes.studentBook(chat.coach.slug))
                    : null,
                // Nothing to report or block until there is a chat.
                onMenu: chat?.conversationId == null
                    ? null
                    : () => _menu(chat!),
              ),
              Expanded(
                child: HcPageFoot(
                  page: body,
                  kept: chat != null && _writes(chat)
                      ? (joined) => _composer(joined: joined)
                      : null,
                  foot: chat == null ? null : _foot(chat),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _writes(StudentChat chat) => chat.blocked == null && chat.canWrite;

  Widget _composer({required bool joined}) => ChatComposer(
    side: ChatSide.student,
    controller: _text,
    sending: _sending,
    error: _error,
    onSend: _send,
    onChanged: () => setState(() {}),
    joined: joined,
  );

  /// Under the box to write in, the coach's WhatsApp. In place of the box, the
  /// blocked line, or why this login can't write here with the way to fix it.
  Widget? _foot(StudentChat chat) {
    final c = context.colors;
    if (chat.blocked != null) {
      return ChatBlockedNotice(
        line: chat.blockedLine ?? '',
        canUnblock: chat.blocked == ChatBlock.byYou,
        error: _error,
        onUnblock: () => _try(() => _chat.setBlocked(false)),
      );
    }
    if (!chat.canWrite) {
      return switch (chat.writeLine) {
        null => null,
        final line => _CantWrite(
          line: line,
          error: _error,
          onAddNumber: _addNumber,
        ),
      };
    }
    return switch (chat.whatsappUrl) {
      null => null,
      final url => Container(
        color: c.paper,
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space12,
          0,
          HiCoachShape.space12,
          HiCoachShape.space8,
        ),
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('chat-whatsapp'),
          onPressed: () => _open(url, failed: "WhatsApp couldn't be opened."),
          style: TextButton.styleFrom(foregroundColor: c.emerald700),
          icon: const Icon(Symbols.photo_library_rounded, size: 20),
          label: const HcWholeWords('Send a photo or video on WhatsApp'),
        ),
      ),
    };
  }
}

/// The person can read the chat but not write in it here: the API's [line]
/// ("Add your WhatsApp number to send messages.") and a button to the screen
/// that asks for it.
class _CantWrite extends StatelessWidget {
  const _CantWrite({
    required this.line,
    required this.error,
    required this.onAddNumber,
  });

  final String line;
  final String? error;
  final VoidCallback onAddNumber;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: c.paper,
        border: Border(top: BorderSide(color: c.line)),
      ),
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space16,
        HiCoachShape.space12,
        HiCoachShape.space16,
        HiCoachShape.space12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space8,
        children: [
          if (error case final error?)
            Text(
              error,
              style: HiCoachText.caption.copyWith(
                color: c.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          Text(line, style: HiCoachText.label.copyWith(color: c.grey)),
          FilledButton(
            key: const ValueKey('chat-add-number'),
            onPressed: onAddNumber,
            child: const HcWholeWords(
              'Add your WhatsApp number',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
