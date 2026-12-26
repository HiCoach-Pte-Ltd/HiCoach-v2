import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/push_opening.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/session_controller.dart' show Side;
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../../core/widgets/refusal.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/told.dart';
import '../../core/widgets/whole_text.dart';
import 'close_account_controller.dart';
import 'close_account_models.dart';
import 'rates_screen.dart' show SettingsPage;

/// "Close your account", from the bottom of the coach's Settings and of the
/// student's and parent's Account (docs/requirements.md, "A coach who leaves"
/// and "A student or parent who leaves", built 22 Dec 2026). The API says
/// what closing does, what HiCoach keeps, and either what must be finished
/// first or the word to type; it also checks the word. Once the account is
/// closed the app is signed out to the sign-in screen, which says so.
class CloseAccountScreen extends ConsumerStatefulWidget {
  const CloseAccountScreen({super.key, required this.side, required this.back});

  /// The screens it was opened from: the API is asked at that side's address.
  final Side side;

  /// Where Back goes when the screen was opened by its address.
  final String back;

  /// The title while the API's own hasn't loaded; the Settings row's words.
  static const title = 'Close your account';

  @override
  ConsumerState<CloseAccountScreen> createState() => _CloseAccountScreenState();
}

class _CloseAccountScreenState extends ConsumerState<CloseAccountScreen> {
  final _word = TextEditingController();
  bool _busy = false;

  /// The API's refusal of the typed word, shown under the field.
  String? _wordError;

  /// Any other refusal, such as a booking that arrived meanwhile.
  String? _error;

  late final _provider = closeAccountProvider(widget.side);

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  /// Round the word's box, to scroll to it.
  final _box = GlobalKey();

  Future<void> _close() async {
    setState(() {
      _busy = true;
      _wordError = null;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      final credit = ref.read(_provider).value?.confirm?.credit;
      await ref.read(_provider.notifier).close(_word.text, credit: credit);
      // Signed out: the router leaves for the sign-in screen.
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      final code = e is ApiError ? e.code : '';
      setState(() {
        if (code == 'close_word') {
          _wordError = refusalMessage(e);
          // The box is far down from the button on most phones.
          bringIntoView(() => _box.currentContext);
        } else {
          _error = refusalMessage(e);
          // The sentence asks for the word again, once they have read.
          if (code == 'close_credit_changed') _word.clear();
        }
      });
      // Something became outstanding, or the unused credit is not what was
      // read: the screen now says so.
      if (code == 'close_outstanding' || code == 'close_credit_changed') {
        ref.invalidate(_provider);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Opens the screen where an outstanding thing is finished. Back returns
  /// here, and the list is read again.
  Future<void> _finish(String address) async {
    await ref.read(pushOpeningProvider).openAddress(address);
    if (mounted) ref.invalidate(_provider);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(_provider);
    final page = state.value;
    if (page == null) {
      return SettingsPage(
        title: CloseAccountScreen.title,
        back: widget.back,
        children: [
          if (state.hasError)
            _Failed(onRetry: () => ref.invalidate(_provider))
          else
            Padding(
              padding: const EdgeInsets.only(top: HiCoachShape.space40),
              child: Center(
                child: CircularProgressIndicator(
                  color: c.emerald700,
                  semanticsLabel: 'Loading',
                ),
              ),
            ),
        ],
      );
    }

    final outstanding = page.outstanding;
    final confirm = page.confirm;
    return SettingsPage(
      title: page.title,
      back: widget.back,
      action: confirm == null
          ? null
          : FilledButton(
              key: const ValueKey('close-account-button'),
              onPressed: _busy ? null : _close,
              // The brand's danger fill with Paper on it (5.16:1), not the
              // primary Emerald: this can't be undone.
              style: ButtonStyle(
                backgroundColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.disabled)) return c.paper2;
                  if (states.contains(WidgetState.pressed)) return c.dangerDeep;
                  return c.danger;
                }),
                foregroundColor: WidgetStateProperty.resolveWith(
                  (states) =>
                      states.contains(WidgetState.disabled) ? c.grey : c.paper,
                ),
              ),
              child: _busy
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: c.grey,
                        semanticsLabel: 'Closing your account',
                      ),
                    )
                  : HcWholeWords(confirm.button, textAlign: TextAlign.center),
            ),
      children: [
        if (outstanding != null) ...[
          HcSectionLabel(outstanding.title),
          const SizedBox(height: HiCoachShape.space4),
          HcWholeWords(
            outstanding.line,
            style: HiCoachText.bodyText.copyWith(color: c.ink),
          ),
          const SizedBox(height: HiCoachShape.space12),
          HcList(
            key: const ValueKey('close-account-outstanding'),
            children: [
              for (final item in outstanding.items)
                HcListRow(
                  key: ValueKey('close-account-${item.code}'),
                  icon: Symbols.pending_actions_rounded,
                  title: item.line,
                  sub: item.where,
                  onTap: item.address == null
                      ? null
                      : () => _finish(item.address!),
                  trailing: item.address == null
                      ? null
                      : ExcludeSemantics(
                          child: Icon(
                            Symbols.chevron_right_rounded,
                            color: c.grey,
                          ),
                        ),
                ),
            ],
          ),
          const SizedBox(height: HiCoachShape.space24),
        ],
        if (page.credit case final credit?) ...[
          _Lines(credit),
          const SizedBox(height: HiCoachShape.space24),
        ],
        _Lines(page.does, more: page.ownEventsLine),
        const SizedBox(height: HiCoachShape.space24),
        _Lines(page.kept),
        if (confirm != null) ...[
          const SizedBox(height: HiCoachShape.space24),
          Text(
            confirm.line,
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
          const SizedBox(height: HiCoachShape.space12),
          KeyedSubtree(
            key: _box,
            child: HcTextField(
              key: const ValueKey('close-account-word'),
              label: confirm.label,
              controller: _word,
              search: true,
              enabled: !_busy,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.done,
              maxLength: 20,
              errorText: _wordError,
              // The refusal was about what was typed before.
              onChanged: (_) {
                if (_wordError != null) setState(() => _wordError = null);
              },
              onSubmitted: (_) {
                if (!_busy) _close();
              },
            ),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: HiCoachShape.space16),
          HcRefusal(_error!, key: const ValueKey('close-account-error')),
        ],
      ],
    );
  }
}

/// A heading and the API's sentences under it, one to a paragraph.
class _Lines extends StatelessWidget {
  const _Lines(this.section, {this.more});

  final ClosureLines section;

  /// One more sentence, after the section's own.
  final String? more;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        HcSectionLabel(section.title),
        for (final line in [...section.lines, ?more])
          Text(line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
      ],
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: HiCoachShape.space40),
      child: Column(
        spacing: HiCoachShape.space16,
        children: [
          HcTold(
            child: Text(
              "Couldn't load this. Nothing has been closed.",
              textAlign: TextAlign.center,
              style: HiCoachText.bodyStrong.copyWith(color: c.ink),
            ),
          ),
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}
