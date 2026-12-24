import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api/api_error.dart';
import '../core/auth/session_controller.dart';
import '../core/widgets/ink_band.dart';
import 'theme/hicoach_colors.dart';
import 'theme/hicoach_text.dart';
import 'theme/hicoach_theme.dart';

/// HiCoach's line on top of every screen, null when there is none
/// (docs/requirements.md, "The app", "The line on top"): staff's own, which
/// comes with the "must I update?" answer, or the sentence of a page the
/// server refused with one meant for people. Staff's goes first.
final appLineProvider = NotifierProvider<AppLine, String?>(AppLine.new);

class AppLine extends Notifier<String?> {
  String? _staffs;
  String? _refusal;

  /// What the person closed. It is back the next time the app starts, and
  /// for the next person who signs in.
  final _closed = <String>{};

  @override
  String? build() {
    ref.listen(
      sessionControllerProvider.select((s) => s is SignedIn ? s.user.id : null),
      (before, _) {
        if (before == null) return;
        _closed.clear();
        forgetRefusal();
      },
    );
    return null;
  }

  /// The server's answer at the start and at each return: [words] or none.
  void fromStaff(Object? words) {
    _staffs = words is String && words.trim().isNotEmpty ? words : null;
    _show();
  }

  void refused(String words) {
    _refusal = words;
    _show();
  }

  /// Back at the front: a page that is still refused says so again.
  void forgetRefusal() {
    _refusal = null;
    _show();
  }

  void close() {
    if (state != null) _closed.add(state!);
    _show();
  }

  void _show() => state = [
    ?_staffs,
    ?_refusal,
  ].where((words) => !_closed.contains(words)).firstOrNull;
}

/// The answer came, but not as this app knows it.
bool _unreadable(Object error) =>
    error is FormatException || error is TypeError;

/// How a screen that failed to load is tried again by itself: as Riverpod
/// does, but not for an answer that would come again: one the app can't read,
/// or a no ([refused]).
Duration? retryLoading(int count, Object error) =>
    _unreadable(error) || refused(error)
    ? null
    : ProviderContainer.defaultRetry(count, error);

/// Says so on top when a screen can't read what the server answered: most
/// screens say only that they couldn't load, and "Try again" never helps an
/// app that is older than the server.
final class UnreadableAnswers extends ProviderObserver {
  const UnreadableAnswers();

  @override
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) {
    if (!_unreadable(error)) return;
    // Not in the middle of a build.
    scheduleMicrotask(
      () => context.container
          .read(appLineProvider.notifier)
          .refused(unreadableAnswer),
    );
  }
}

/// The app under HiCoach's line, or alone when there is none. The line takes
/// its height from the screen below it, so nothing is covered.
class AppLineFrame extends ConsumerWidget {
  const AppLineFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final line = ref.watch(appLineProvider);
    return UnderLine(
      line: line == null
          ? null
          : _Line(line, maxHeight: MediaQuery.sizeOf(context).height * 0.25),
      child: child,
    );
  }
}

/// [child] under a [line] at the top of the window, or alone.
class UnderLine extends StatelessWidget {
  const UnderLine({super.key, required this.line, required this.child});

  final Widget? line;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final line = this.line;
    final media = MediaQuery.of(context);
    // The same widgets with and without a line, so the screens keep their
    // place when it comes or goes.
    return Column(
      children: [
        if (line != null) AnnotatedRegion(value: darkStatusBar, child: line),
        Expanded(
          key: const ValueKey('under-the-line'),
          // Its own semantics container: a page blocks what was painted before
          // it, which would hide the line from screen readers.
          child: Semantics(
            container: line != null,
            child: LayoutBuilder(
              builder: (context, box) => MediaQuery(
                data: line == null
                    ? media
                    : media
                          .removePadding(removeTop: true)
                          .copyWith(
                            size: Size(media.size.width, box.maxHeight),
                          ),
                child: child,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Line extends ConsumerWidget {
  const _Line(this.words, {required this.maxHeight});

  final String words;
  final double maxHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    return Material(
      color: c.goldTint,
      shape: Border(bottom: BorderSide(color: c.goldSoft)),
      child: SafeArea(
        bottom: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                // Very large text on a small phone scrolls.
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    HiCoachShape.margin,
                    HiCoachShape.space12,
                    0,
                    HiCoachShape.space12,
                  ),
                  child: Semantics(
                    container: true,
                    liveRegion: true,
                    child: Text(
                      words,
                      style: HiCoachText.label.copyWith(
                        color: c.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              // No tooltip: this sits above the screens, where none can show.
              IconButton(
                onPressed: ref.read(appLineProvider.notifier).close,
                icon: Icon(
                  Symbols.close_rounded,
                  color: c.ink,
                  semanticLabel: 'Close this line',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
