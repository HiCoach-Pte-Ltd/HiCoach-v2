import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/models/line_names.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/ink_band.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/phone_back.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/refusal.dart';
import '../../core/widgets/whole_text.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber;
import 'chat_link.dart';
import 'chat_models.dart';

// The parts of a chat the coach's app and the student's side share
// (docs/requirements.md, "Chat, 8 Dec 2026"): the top, the messages by day
// with "Seen", a card, the box to write in, the blocked notice, the sheets
// and a row of the Messages list. Each screen keeps its own rules and words.

/// The longest message the API takes.
const chatMessageMaxLength = 2000;

/// Whose app the chat is in, where the two look different.
enum ChatSide { coach, student }

/// What the chat's menu offers.
enum ChatMenu { report, block, unblock }

/// The top of a chat: Back, the other person's photo and name, a line under
/// it, and the menu once the chat has loaded. Dark on a phone, as every page's
/// top (docs/brand.md, "One kind of page top").
class ChatHeader extends StatelessWidget {
  const ChatHeader({
    super.key,
    required this.name,
    required this.photoUrl,
    required this.line,
    required this.onBack,
    required this.onMenu,
    this.onBook,
    this.short = false,
  });

  /// Whether [room] is what the keyboard or a phone on its side leaves, too
  /// little with large text for a name and a line of several rows.
  static bool shortOf(BuildContext context, BoxConstraints room) =>
      HcLayout.largeTextOf(context) && room.maxHeight < 420;

  /// The name alone, on one row.
  final bool short;

  final String? name;
  final String? photoUrl;

  /// "Parent of Chloe", or "Usually replies within 1 hour".
  final String? line;
  final VoidCallback onBack;

  /// Null while there is no menu to open.
  final VoidCallback? onMenu;

  /// "Book" on the student's side; null when the coach can't be booked.
  final VoidCallback? onBook;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final name = this.name;
    final dark = HcPageBand.darkOf(context);
    final ink = dark ? c.paper : c.ink;
    final side = ButtonStyle(side: hcButtonSide(c, onDark: dark));
    // Large text gives the name and the line a second row before cutting, and
    // so does "Book" beside the line. With large text "Book" is an icon.
    final large = HcLayout.crowdedOf(context);
    // Above 200%, where the words beside the photo took half of a small screen,
    // the name keeps to one row and the line goes under it all.
    final under = MediaQuery.textScalerOf(context).scale(1) > 2;
    final lineStyle = HiCoachText.caption.copyWith(
      color: dark ? c.greyOnDark : c.grey,
    );
    final bookLabel = 'Book a lesson with $name';
    final row = Row(
      children: [
        HcPhoneBack(
          onBack: onBack,
          builder: (back) => IconButton(
            tooltip: 'Back',
            onPressed: back,
            icon: Icon(Symbols.chevron_left_rounded, color: ink),
            style: side,
          ),
        ),
        if (name != null) ...[
          HcAvatar(name: name, photoUrl: photoUrl, onDark: dark),
          const SizedBox(width: HiCoachShape.space12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: short || under
                      ? HcWholeText(
                          name,
                          style: HiCoachText.bodyStrong.copyWith(color: ink),
                        )
                      : HcWholeWords(
                          name,
                          maxLines: large ? 2 : 1,
                          style: HiCoachText.bodyStrong.copyWith(color: ink),
                        ),
                ),
                if (line case final line? when !short && !under)
                  HcWholeWords(
                    line,
                    maxLines: large || onBook != null ? 2 : 1,
                    style: lineStyle,
                  ),
              ],
            ),
          ),
          if (onBook != null && large)
            IconButton(
              key: const ValueKey('chat-book'),
              tooltip: bookLabel,
              onPressed: onBook,
              icon: Icon(Symbols.calendar_add_on_rounded, color: ink),
              style: side,
            )
          else if (onBook != null)
            HcBandButton(
              'Book',
              key: const ValueKey('chat-book'),
              semanticsLabel: bookLabel,
              onPressed: onBook,
            ),
          if (onMenu != null)
            IconButton(
              key: const ValueKey('chat-menu'),
              tooltip: 'Report or block',
              onPressed: onMenu,
              icon: Icon(Symbols.more_horiz_rounded, color: ink),
              style: side,
            ),
        ],
      ],
    );
    const padding = EdgeInsets.fromLTRB(
      HiCoachShape.space8,
      HiCoachShape.space8,
      HiCoachShape.space16,
      HiCoachShape.space12,
    );
    final top = switch (line) {
      final line? when under && !short && name != null => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          row,
          Padding(
            padding: const EdgeInsets.only(left: HiCoachShape.space12),
            child: HcWholeWords(line, style: lineStyle),
          ),
        ],
      ),
      _ => row,
    };
    return dark
        ? HcInkBand(padding: padding, child: top)
        : DecoratedBox(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.line)),
            ),
            child: Padding(padding: padding, child: top),
          );
  }
}

/// The messages, the oldest at the top, drawn from the bottom so the chat
/// opens at the latest; the day above the first message of each day, "Seen"
/// under the person's own last one once it is read, and "Earlier messages"
/// at the top while there are more. A screen reader hears who wrote each
/// message, and one from the other person or HiCoach as it arrives. Words can be
/// copied: a long press, or dragging over them with a mouse.
class ChatMessageList extends StatefulWidget {
  const ChatMessageList({
    super.key,
    required this.other,
    required this.messages,
    required this.hasEarlier,
    required this.loadingEarlier,
    required this.onEarlier,
    required this.emptyLine,
    required this.card,
    this.end,
  });

  /// Under the last message, across the whole width: what stands at the bottom
  /// of the screen when there is no room for it there (HcPageFoot).
  final Widget? end;

  /// The other person's first name.
  final String other;

  final List<ChatMessage> messages;
  final bool hasEarlier;
  final bool loadingEarlier;
  final VoidCallback onEarlier;

  /// What shows while there are no messages.
  final String emptyLine;

  /// How a card is drawn on this side; a screen reader hears who sent it.
  final Widget Function(ChatCard card, String saidBy) card;

  @override
  State<ChatMessageList> createState() => _ChatMessageListState();
}

class _ChatMessageListState extends State<ChatMessageList> {
  final _scroll = ScrollController();

  /// Finds a message on the screen, by its id.
  final _bubbles = <String, GlobalKey>{};

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  String _saidBy(ChatMessage m) =>
      m.mine ? 'You' : m.from ?? sentenceCase(widget.other);

  /// How far down the screen a message is, or null when it isn't drawn.
  double? _top(String id) {
    final box = _bubbles[id]?.currentContext?.findRenderObject();
    return box is RenderBox && box.attached
        ? box.localToGlobal(Offset.zero).dy
        : null;
  }

  /// The list is drawn from the bottom, so a new message would push what
  /// someone further up is reading. It stays where it was. Their own new
  /// message brings them to the end.
  void _keepPlace(List<ChatMessage> before, {required bool toEnd}) {
    if (!_scroll.hasClients || _scroll.offset < _nearEnd) return;
    String? id;
    double? top;
    for (final m in before.reversed) {
      top = _top(m.id);
      if (top != null) {
        id = m.id;
        break;
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (toEnd) return _toEnd();
      final now = id == null ? null : _top(id);
      if (now != null && now != top) {
        _scroll.jumpTo(_scroll.offset + top! - now);
      }
    });
  }

  /// Twice: messages below that were never drawn move the list as it gets there.
  void _toEnd() {
    _scroll.jumpTo(0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  /// Someone this close to the end follows the newest message.
  static const _nearEnd = 80.0;

  /// Says what arrived since the last build, once: "Lisa: See you at 8."
  /// Earlier messages are put in front, so they stay silent, as does a chat
  /// with another screen on top.
  @override
  void didUpdateWidget(ChatMessageList old) {
    super.didUpdateWidget(old);
    final known = {for (final m in old.messages) m.id};
    final added = widget.messages.reversed
        .takeWhile((m) => !known.contains(m.id))
        .toList()
        .reversed;
    if (added.isNotEmpty && known.isNotEmpty) {
      _keepPlace(old.messages, toEnd: added.last.mine);
    }
    final arrived = added.where((m) => !m.mine);
    if (arrived.isEmpty || !(ModalRoute.isCurrentOf(context) ?? true)) return;
    SemanticsService.sendAnnouncement(
      View.of(context),
      [for (final m in arrived) '${_saidBy(m)}: ${m.text}'].join(' '),
      TextDirection.ltr,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final messages = widget.messages;
    final end = widget.end;
    if (messages.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(HiCoachShape.margin),
                child: Text(
                  widget.emptyLine,
                  textAlign: TextAlign.center,
                  style: HiCoachText.bodyText.copyWith(color: c.grey),
                ),
              ),
              ?end,
            ],
          ),
        ),
      );
    }
    String? lastMine;
    for (final m in messages) {
      if (m.mine) lastMine = m.id;
    }
    return LayoutBuilder(
      builder: (context, box) {
        final items = <Widget>[
          if (widget.hasEarlier)
            Center(
              child: TextButton(
                onPressed: widget.loadingEarlier ? null : widget.onEarlier,
                child: const Text('Earlier messages'),
              ),
            ),
        ];
        String? day;
        for (final m in messages) {
          if (m.day != day) {
            day = m.day;
            items.add(_DayLabel(day: m.day));
          }
          items.add(
            _Bubble(
              key: _bubbles[m.id] ??= GlobalKey(),
              message: m,
              saidBy: _saidBy(m),
              seen: m.seen && m.id == lastMine,
              maxWidth: box.maxWidth * 0.78,
              card: widget.card,
            ),
          );
        }
        return SelectionArea(
          child: ListView(
            controller: _scroll,
            reverse: true,
            // A message with words selected would be kept once scrolled out of
            // sight, and the list then fails when a new message moves it along.
            addAutomaticKeepAlives: false,
            padding: const EdgeInsets.only(top: HiCoachShape.space12),
            children: [
              // There without [end] too, so the messages keep their places
              // (and words selected in one) as it comes and goes.
              Padding(
                padding: const EdgeInsets.only(top: HiCoachShape.space12),
                child: end,
              ),
              for (final item in items.reversed)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: HiCoachShape.space16,
                  ),
                  child: item,
                ),
            ],
          ),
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

/// One message: the person's own on the right on Emerald 100, the other
/// person's on the left on Paper, HiCoach's on the left with its name. The
/// time sits under it, with "Seen" when [seen].
class _Bubble extends StatelessWidget {
  const _Bubble({
    super.key,
    required this.message,
    required this.saidBy,
    required this.seen,
    required this.maxWidth,
    required this.card,
  });

  final ChatMessage message;
  final String saidBy;
  final bool seen;
  final double maxWidth;
  final Widget Function(ChatCard card, String saidBy) card;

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
              if (message.card case final cardJson?)
                card(cardJson, saidBy)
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
                      if (message.from case final from?)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            from,
                            style: HiCoachText.caption.copyWith(
                              color: c.emerald800,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      if (message.parts.isNotEmpty)
                        ChatTextWithLinks(
                          parts: message.parts,
                          saidBy: message.from == null ? saidBy : null,
                        )
                      else
                        HcWholeWords(
                          message.text,
                          // Which side it is on says who wrote it; HiCoach's
                          // has its name above.
                          semanticsLabel: message.from == null
                              ? '$saidBy: ${message.text}'
                              : null,
                          style: HiCoachText.bodyText.copyWith(color: c.ink),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 2),
              // After a card's own button, as it is drawn.
              Semantics(
                container: message.card != null,
                child: Text(
                  seen ? '${message.time} · Seen' : message.time,
                  style: HiCoachText.caption.copyWith(color: c.grey),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A card in the chat: a lesson or the coach's booking page, with its title,
/// lines and status line. The coach's opens its lesson when [onTap] is given;
/// the student's has its [action] under the lines.
class ChatCardView extends StatelessWidget {
  const ChatCardView({
    super.key,
    required this.card,
    required this.saidBy,
    this.onTap,
    this.action,
  });

  final ChatCard card;

  /// Who sent it, for a screen reader: "You", "Lisa" or "HiCoach".
  final String saidBy;
  final VoidCallback? onTap;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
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
                HcWholeWords(
                  card.title,
                  semanticsLabel: '$saidBy: ${card.title}',
                  style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                ),
                for (final line in card.lines)
                  HcWholeWords(
                    SgFormat.wholeTimes(line),
                    style: HiCoachText.label.copyWith(color: c.grey),
                  ),
                if (card.statusLine case final status?)
                  Padding(
                    padding: const EdgeInsets.only(top: HiCoachShape.space4),
                    child: Text(
                      status,
                      style: HiCoachText.caption.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                if (action case final action?)
                  Padding(
                    padding: const EdgeInsets.only(top: HiCoachShape.space8),
                    child: action,
                  ),
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: HiCoachShape.space8),
            Icon(Symbols.chevron_right_rounded, size: 20, color: c.grey),
          ],
        ],
      ),
    );
    final tap = onTap;
    if (tap == null) return box(false);
    return HcPressable(
      onTap: tap,
      radius: BorderRadius.circular(HiCoachShape.radiusMd),
      tapInBuilder: true,
      builder: (context, pressed) => HcTapSemantics(
        inBuilder: true,
        button: true,
        container: true,
        onTap: tap,
        child: box(pressed),
      ),
    );
  }
}

/// A message on its way from the box ([box]) to a chat that shows [shown].
class ChatSending {
  ChatSending(this.box, List<ChatMessage> shown)
    : _typed = box.text,
      _last = shown.lastOrNull?.id;

  final TextEditingController box;
  final String _typed;

  /// The last message before it.
  final String? _last;

  String get text => _typed.trim();

  /// Whether it is in the chat as it now stands ([shown]). A send whose
  /// answer was lost on the way may have been taken all the same.
  bool landedIn(List<ChatMessage> shown) => shown.reversed
      .takeWhile((m) => m.id != _last)
      .any((m) => m.mine && m.card == null && m.text == text);

  /// Takes it out of the box. What was typed after it while it was on its way
  /// stays.
  void clear() {
    if (!box.text.startsWith(_typed)) return;
    final rest = box.text.substring(_typed.length).trimLeft();
    box.value = TextEditingValue(
      text: rest,
      selection: TextSelection.collapsed(offset: rest.length),
    );
  }
}

/// The box to write in, with Send. The coach's has the "+" beside it
/// ([onAdd]); the student's Send is the brand's primary look, Ink on Emerald
/// 500, as drawn (design/student, Chat). [joined] says something of the same
/// bar follows right under it.
class ChatComposer extends StatelessWidget {
  const ChatComposer({
    super.key,
    required this.side,
    required this.controller,
    required this.sending,
    required this.error,
    required this.onSend,
    required this.onChanged,
    this.onAdd,
    this.joined = false,
  });

  final ChatSide side;
  final TextEditingController controller;
  final bool sending;

  /// A refusal, said above the box; what was typed stays.
  final String? error;
  final VoidCallback onSend;
  final VoidCallback onChanged;
  final VoidCallback? onAdd;
  final bool joined;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final large = HcLayout.largeTextOf(context);
    final canSend = !sending && controller.text.trim().isNotEmpty;
    final student = side == ChatSide.student;
    return Container(
      decoration: BoxDecoration(
        color: c.paper,
        border: Border(top: BorderSide(color: c.line)),
      ),
      padding: EdgeInsets.fromLTRB(
        student ? HiCoachShape.space12 : HiCoachShape.space8,
        HiCoachShape.space8,
        HiCoachShape.space12,
        joined ? 0 : HiCoachShape.space8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (error case final error?)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                HiCoachShape.space8,
                0,
                0,
                HiCoachShape.space8,
              ),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: HiCoachText.caption.copyWith(
                    color: c.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (onAdd case final add?)
                IconButton(
                  key: const ValueKey('chat-add'),
                  tooltip:
                      'Send a lesson, your booking page, a photo or a video',
                  onPressed: sending ? null : add,
                  icon: Icon(
                    Symbols.add_circle_rounded,
                    color: sending ? c.grey : c.ink,
                  ),
                ),
              Expanded(
                // The box's name for a screen reader once something is typed:
                // the example text, read until then, is gone.
                // A container, so the box stays the same one when the name
                // comes: a browser would empty it at each letter.
                child: Semantics(
                  container: true,
                  label: controller.text.isEmpty ? null : 'Message',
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
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: large ? null : 'Message',
                      hint: large
                          ? HcWholeWords(
                              'Message',
                              style: HiCoachText.bodyText.copyWith(
                                color: c.grey,
                              ),
                            )
                          : null,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: HiCoachShape.space8),
              IconButton(
                key: const ValueKey('chat-send'),
                tooltip: 'Send',
                onPressed: canSend ? onSend : null,
                style: IconButton.styleFrom(
                  backgroundColor: student ? c.emerald500 : c.emerald700,
                  foregroundColor: student ? c.ink : c.paper,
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

/// In a blocked chat, in place of the box to write in: [line], and Unblock
/// for the one who blocked.
class ChatBlockedNotice extends StatelessWidget {
  const ChatBlockedNotice({
    super.key,
    required this.line,
    required this.canUnblock,
    required this.error,
    required this.onUnblock,
  });

  final String line;
  final bool canUnblock;
  final String? error;
  final VoidCallback onUnblock;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final words = HcWholeWords(
      line,
      style: HiCoachText.label.copyWith(color: c.grey),
    );
    final unblock = canUnblock
        ? TextButton(
            key: const ValueKey('chat-unblock'),
            onPressed: onUnblock,
            child: const HcWholeWords('Unblock'),
          )
        : null;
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
          if (error case final error?)
            Padding(
              padding: const EdgeInsets.only(bottom: HiCoachShape.space8),
              child: HcRefusal(error),
            ),
          // With large text Unblock goes under the line: beside it, words
          // would split.
          if (HcLayout.largeTextOf(context)) ...[
            words,
            if (unblock != null)
              Align(alignment: Alignment.centerLeft, child: unblock),
          ] else
            Row(
              children: [
                Expanded(child: words),
                ?unblock,
              ],
            ),
        ],
      ),
    );
  }
}

/// A sheet's frame: the grabber, a heading, then [children].
class ChatSheet extends StatelessWidget {
  const ChatSheet({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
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

/// The chat's menu: report the chat, or block the other person (unblock
/// once [blockedByMe]). No "Block" row unless [canBlock]: there is nobody to
/// block once a coach has closed their account. Pops the [ChatMenu] picked.
class ChatMenuSheet extends StatelessWidget {
  const ChatMenuSheet({
    super.key,
    required this.firstName,
    required this.blockedByMe,
    this.canBlock = true,
  });

  final String firstName;
  final bool blockedByMe;
  final bool canBlock;

  @override
  Widget build(BuildContext context) {
    final first = firstName;
    return ChatSheet(
      title: 'Chat with $first',
      children: [
        HcList(
          children: [
            HcListRow(
              key: const ValueKey('menu-report'),
              icon: Symbols.flag_rounded,
              title: 'Report this chat',
              sub: 'Send it to HiCoach to look at',
              onTap: () => Navigator.of(context).pop(ChatMenu.report),
            ),
            if (blockedByMe)
              HcListRow(
                key: const ValueKey('menu-unblock'),
                icon: Symbols.block_rounded,
                title: 'Unblock $first',
                sub: 'You can both send messages again',
                onTap: () => Navigator.of(context).pop(ChatMenu.unblock),
              )
            else if (canBlock)
              HcListRow(
                key: const ValueKey('menu-block'),
                icon: Symbols.block_rounded,
                title: 'Block $first',
                sub: 'Stop messages in this chat',
                onTap: () => Navigator.of(context).pop(ChatMenu.block),
              ),
          ],
        ),
      ],
    );
  }
}

/// "Block Lisa?": what it does, and a second tap to do it. Pops true to
/// block.
class ChatBlockSheet extends StatelessWidget {
  const ChatBlockSheet({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ChatSheet(
      title: 'Block $name?',
      children: [
        Text(
          'Neither of you will be able to send messages in this chat until '
          'you unblock. Lessons already booked stay as they are.',
          style: HiCoachText.bodyText.copyWith(color: c.grey),
        ),
        OutlinedButton(
          style: dangerButtonStyle(c),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text('Block $name'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Go back'),
        ),
      ],
    );
  }
}

/// "Report this chat": what happened, sent to HiCoach with the chat. [onSend]
/// gives the notice to show once it is sent, and the sheet pops with it, or
/// says it over the chat when it was closed by hand meanwhile.
class ChatReportSheet extends StatefulWidget {
  const ChatReportSheet({super.key, required this.onSend});

  final Future<String> Function(String reason) onSend;

  @override
  State<ChatReportSheet> createState() => _ChatReportSheetState();
}

class _ChatReportSheetState extends State<ChatReportSheet> {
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
    final messenger = ScaffoldMessenger.of(context);
    try {
      final notice = await widget.onSend(reason);
      if (saidOnceClosed(this, messenger, notice) || !mounted) return;
      closeLessonSheet(context, notice);
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _error = refusalMessage(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ChatSheet(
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
          enabled: !_sending,
          maxLength: 500,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
        ),
        if (_error case final error?) HcRefusal(error),
        FilledButton(
          onPressed: _sending ? null : _send,
          child: Text(_sending ? 'Sending…' : 'Send to HiCoach'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).maybePop(),
          child: const Text('Go back'),
        ),
      ],
    );
  }
}

/// One chat in a Messages list: who, a line under the name when there is
/// one, the last message on one line, when, and the unread count.
class ChatRow extends StatelessWidget {
  const ChatRow({
    super.key,
    required this.name,
    required this.photoUrl,
    required this.line,
    required this.preview,
    required this.when,
    required this.unread,
    required this.onTap,
  });

  final String name;
  final String? photoUrl;

  /// "Parent of Chloe", or null.
  final String? line;
  final String preview;

  /// "8:30 am", "Yesterday", "Wed" or "5 Dec".
  final String when;
  final int unread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final hasUnread = unread > 0;
    final large = HcLayout.crowdedOf(context);
    final nameText = HcWholeWords(
      name,
      maxLines: large ? 2 : 1,
      style: HiCoachText.bodyStrong.copyWith(color: c.ink),
    );
    final whenText = Text(
      when,
      style: HiCoachText.caption.copyWith(
        color: hasUnread ? c.emerald800 : c.grey,
      ),
    );
    return HcPressable(
      onTap: onTap,
      tapInBuilder: true,
      builder: (context, pressed) => HcTapSemantics(
        inBuilder: true,
        container: true,
        button: true,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space16,
            vertical: HiCoachShape.space12,
          ),
          color: pressed ? c.emerald50 : c.paper,
          child: Row(
            children: [
              HcAvatar(name: name, photoUrl: photoUrl),
              const SizedBox(width: HiCoachShape.space12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // With large text, when goes under the name, which
                    // no longer leaves it room beside.
                    if (large) ...[
                      nameText,
                      whenText,
                    ] else
                      Row(
                        children: [
                          Expanded(child: nameText),
                          const SizedBox(width: HiCoachShape.space8),
                          whenText,
                        ],
                      ),
                    if (line case final line?)
                      Text(
                        line,
                        maxLines: large ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: HiCoachText.caption.copyWith(color: c.grey),
                      ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Expanded(
                          child: HcWholeWords(
                            preview,
                            maxLines: large ? 2 : 1,
                            style: HiCoachText.label.copyWith(
                              color: hasUnread ? c.ink : c.grey,
                              fontWeight: hasUnread ? FontWeight.w600 : null,
                            ),
                          ),
                        ),
                        if (hasUnread) ...[
                          const SizedBox(width: HiCoachShape.space8),
                          _UnreadCount(count: unread),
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
          constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: c.emerald700,
            borderRadius: BorderRadius.circular(HiCoachShape.radiusPill),
          ),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              count > 99 ? '99+' : '$count',
              style: HiCoachText.badge.copyWith(color: c.paper),
            ),
          ),
        ),
      ),
    );
  }
}

/// A Messages list that couldn't be read: what failed, with Try again. It
/// scrolls, so pulling down tries again too.
class ChatListFailed extends StatelessWidget {
  const ChatListFailed({super.key, required this.onRetry});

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
