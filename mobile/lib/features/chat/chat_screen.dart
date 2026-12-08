import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/avatar.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import 'chat_controller.dart';
import 'chat_models.dart';

/// The longest message the API takes.
const chatMessageMaxLength = 2000;

/// One chat (docs/requirements.md, "Chat, 8 Dec 2026"): the messages, the
/// oldest at the top, and the box to write in. Text only: photos and videos go
/// on WhatsApp, which the button beside the box opens. "Seen" sits under the
/// coach's last message once the other person has read it.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _text = TextEditingController();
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
            _Header(name: thread?.name, line: thread?.line, onBack: _back),
            Divider(color: c.line),
            Expanded(child: body),
            if (thread != null)
              _Composer(
                controller: _text,
                sending: _sending,
                error: _error,
                onSend: _send,
                onChanged: () => setState(() {}),
                onMedia: () => showLessonSheet<void>(
                  context,
                  (_) => _WhatsappSheet(thread: thread),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.name, required this.line, required this.onBack});

  final String? name;
  final String? line;
  final VoidCallback onBack;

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
            icon: Icon(Icons.chevron_left, color: c.ink),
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
    required this.onMedia,
  });

  final TextEditingController controller;
  final bool sending;
  final String? error;
  final VoidCallback onSend;
  final VoidCallback onChanged;
  final VoidCallback onMedia;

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
                key: const ValueKey('chat-media'),
                tooltip: 'Send a photo or video on WhatsApp',
                onPressed: onMedia,
                icon: Icon(Icons.add_photo_alternate_outlined, color: c.ink),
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
                icon: const Icon(Icons.arrow_upward),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Photos and videos aren't sent in the chat (to keep HiCoach's cost low): the
/// sheet opens the other person's WhatsApp chat instead.
class _WhatsappSheet extends ConsumerWidget {
  const _WhatsappSheet({required this.thread});

  final ChatThread thread;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final first = thread.name.split(' ').first;
    final url = thread.whatsappUrl;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space24,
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
                'Send a photo or video on WhatsApp',
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            Text(
              url == null
                  ? "Photos and videos go on WhatsApp, and $first hasn't "
                        'added a WhatsApp number yet.'
                  : 'Chat here is for messages. Photos and videos go to '
                        '$first on WhatsApp.',
              style: HiCoachText.bodyText.copyWith(color: c.grey),
            ),
            if (url != null)
              FilledButton(
                onPressed: () async {
                  // Read before the sheet closes: it takes `ref` with it.
                  final messenger = ScaffoldMessenger.of(context);
                  final sharing = ref.read(sharingProvider);
                  Navigator.of(context).pop();
                  final opened = await sharing.open(Uri.parse(url));
                  if (!opened) {
                    messenger
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        const SnackBar(
                          content: Text("WhatsApp couldn't be opened."),
                        ),
                      );
                  }
                },
                child: const Text('Open WhatsApp'),
              ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                'Go back',
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
