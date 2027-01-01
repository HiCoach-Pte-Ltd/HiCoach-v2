import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import 'typed_text.dart';

/// Design-system TextField: label above (14px medium), a 48px-tall box,
/// optional error text below in Danger (never colour alone: the text says it).
class HcTextField extends StatefulWidget {
  const HcTextField({
    super.key,
    required this.label,
    this.spoken,
    required this.controller,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.obscureText = false,
    this.enabled = true,
    this.errorText,
    this.onChanged,
    this.onSubmitted,
    this.maxLength,
    this.textCapitalization = TextCapitalization.none,
    this.inputFormatters = const [],
    this.maxLines = 1,
    this.search = false,
    this.saved,
  });

  final String label;

  /// The box's name for a screen reader, where [label] needs the words around
  /// it to be clear. [label] when left out.
  final String? spoken;
  final TextEditingController controller;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final bool obscureText;
  final bool enabled;
  final String? errorText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// The most characters the field takes; typing stops there (no counter).
  final int? maxLength;
  final TextCapitalization textCapitalization;

  /// Applied before [maxLength].
  final List<TextInputFormatter> inputFormatters;

  /// How many lines the box grows to as the text wraps (one line by default).
  final int maxLines;

  /// Only finds or confirms something: nothing is lost when the page closes
  /// over it, so nobody is asked (TypedText).
  final bool search;

  /// What HiCoach has now, on a page that stays open once it is saved: the
  /// same words in the box aren't unsaved. Empty when the box starts with words
  /// HiCoach doesn't have.
  final String? saved;

  @override
  State<HcTextField> createState() => _HcTextFieldState();
}

class _HcTextFieldState extends State<HcTextField>
    with AutomaticKeepAliveClientMixin, CountsTyped {
  @override
  TextEditingController get typedIn => widget.controller;

  @override
  bool get counts => widget.enabled && !widget.search;

  @override
  String? get saved => widget.saved;

  @override
  void didUpdateWidget(HcTextField old) {
    super.didUpdateWidget(old);
    follow(old.controller);
    if (widget.enabled && !old.enabled) _keepAfterEnter();
  }

  /// Enter sent what is in the box, and Flutter took the focus out of it.
  bool _entered = false;

  /// Back in the box once Enter is answered (refused, or something to put
  /// right): without this Tab began again at the top of the page. While it is
  /// being sent the box is off, and waits.
  void _keepAfterEnter() {
    if (!_entered) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.enabled) return;
      _entered = false;
      if (keyboardIsNowhere && (ModalRoute.of(context)?.isCurrent ?? true)) {
        focus.requestFocus();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The label is the box's name for a screen reader, so the words above
        // the box aren't read a second time on their own.
        ExcludeSemantics(
          child: Text(
            widget.label,
            style: HiCoachText.label.copyWith(color: c.ink),
          ),
        ),
        const SizedBox(height: 6),
        BoxErrorSaid(
          widget.errorText,
          child: Semantics(
            label: widget.spoken ?? widget.label,
            child: TextField(
              controller: widget.controller,
              focusNode: focus,
              minLines: 1,
              maxLines: widget.maxLines,
              enabled: widget.enabled,
              keyboardType: widget.keyboardType,
              textInputAction: widget.textInputAction,
              autofillHints: widget.autofillHints,
              obscureText: widget.obscureText,
              autocorrect: false,
              enableSuggestions: !widget.obscureText,
              smartDashesType: SmartDashesType.disabled,
              smartQuotesType: SmartQuotesType.disabled,
              textCapitalization: widget.textCapitalization,
              inputFormatters: [
                ...widget.inputFormatters,
                if (widget.maxLength != null)
                  LengthLimitingTextInputFormatter(widget.maxLength),
              ],
              style: HiCoachText.bodyText.copyWith(color: c.ink),
              cursorColor: c.emerald700,
              onChanged: widget.onChanged,
              onSubmitted: (text) {
                widget.onSubmitted?.call(text);
                _entered = true;
                _keepAfterEnter();
              },
              decoration: InputDecoration(
                isDense: false,
                errorText: widget.errorText,
                // A server's sentence is longer than one line on a phone, and
                // longer still with large text: never cut short.
                errorMaxLines: 10,
                errorStyle: HiCoachText.caption.copyWith(
                  color: c.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The person uses a keyboard, and nothing on the page has its focus. After a
/// tap it is false: on a phone a box that got the focus would open the keyboard.
bool get keyboardIsNowhere {
  final manager = FocusManager.instance;
  final focused = manager.primaryFocus;
  return manager.highlightMode == FocusHighlightMode.traditional &&
      (focused == null || focused is FocusScopeNode);
}

/// Reads out the error under a box as it appears, where Flutter doesn't. An
/// [InputDecoration]'s error is a live region only where announcing isn't
/// supported (Android); elsewhere (an iPhone) only a [Form] announces it, and
/// the app has none. With several boxes wrong at once, the first is read, as
/// a Form does.
class BoxErrorSaid extends StatefulWidget {
  const BoxErrorSaid(this.error, {super.key, required this.child});

  final String? error;
  final Widget child;

  @override
  State<BoxErrorSaid> createState() => _BoxErrorSaidState();
}

class _BoxErrorSaidState extends State<BoxErrorSaid> {
  /// Another box's error was read in this frame.
  static bool _saidNow = false;

  Timer? _wait;

  @override
  void initState() {
    super.initState();
    _say();
  }

  @override
  void didUpdateWidget(BoxErrorSaid old) {
    super.didUpdateWidget(old);
    if (old.error != widget.error) _say();
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _say() {
    _wait?.cancel();
    final error = widget.error;
    if (error == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _saidNow || !MediaQuery.supportsAnnounceOf(context)) {
        return;
      }
      _saidNow = true;
      scheduleMicrotask(() => _saidNow = false);
      final view = View.of(context);
      void send() =>
          SemanticsService.sendAnnouncement(view, error, TextDirection.ltr);
      // VoiceOver is still reading the button just pressed: Flutter's Form
      // waits the same second.
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        _wait = Timer(const Duration(seconds: 1), send);
      } else {
        send();
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
