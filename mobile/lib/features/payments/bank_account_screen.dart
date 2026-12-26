import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/session_controller.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../../core/widgets/page_band.dart';
import '../../core/widgets/refusal.dart';
import '../../core/widgets/told.dart';
import '../../core/widgets/waiting.dart';
import '../../core/widgets/whole_text.dart';
import '../settings/rates_screen.dart' show SettingsPage;
import 'bank_account_controller.dart';
import 'bank_account_models.dart';

/// Where the coach's payouts go (docs/requirements.md, "Payouts and
/// earnings", decided 9 Dec 2026): a Singapore bank account, picked from the
/// API's list of banks, with its number and the name on it. The app sends the
/// number to the API, which passes it to Airwallex; the app doesn't store it.
/// Opened from the Wallet tab and from Settings.
class BankAccountScreen extends ConsumerStatefulWidget {
  const BankAccountScreen({super.key});

  @override
  ConsumerState<BankAccountScreen> createState() => _BankAccountScreenState();
}

class _BankAccountScreenState extends ConsumerState<BankAccountScreen> {
  final _number = TextEditingController();
  final _name = TextEditingController();
  String? _bank;
  bool _busy = false;
  String? _bankError;
  String? _numberError;
  String? _nameError;

  /// A refusal that isn't about one field, such as Airwallex being away.
  String? _error;

  @override
  void initState() {
    super.initState();
    // The coach's own name, as most bank accounts have it (decided 9 Dec
    // 2026); they change it when their bank writes it differently.
    final session = ref.read(sessionControllerProvider);
    if (session is SignedIn) _name.text = session.user.name;
  }

  @override
  void dispose() {
    _number.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _save(BankAccountPage page) async {
    final number = _number.text.trim();
    final name = _name.text.trim();
    setState(() {
      _bankError = _bank == null ? 'Choose your bank.' : null;
      _numberError = number.isEmpty ? 'Type your account number.' : null;
      _nameError = name.isEmpty ? 'Type the name on the account.' : null;
      _error = null;
    });
    if (_bankError != null || _numberError != null || _nameError != null) {
      return;
    }

    final current = page.currentLine;
    if (current != null) {
      final sure = await showHcDialog<bool>(
        context,
        (context) => AlertDialog(
          scrollable: true,
          title: HcDialogWords('Replace your $current?'),
          content: HcDialogWords(
            page.replaceLine ?? 'Your next payouts go to the new account.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Not now'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Replace'),
            ),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }

    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await keepUntilDone(
        context,
        bankAccountProvider,
        () => ref
            .read(bankAccountProvider.notifier)
            .save(bank: _bank!, accountNumber: number, accountName: name),
      );
      messenger.showSnackBar(
        const SnackBar(content: Text('Bank account saved.')),
      );
      if (mounted && stillOpen(this)) leaveSaved(context, Routes.settings);
    } on ApiError catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() {
        switch (e.code) {
          case 'bank_unknown':
            _bankError = e.message;
          case 'bank_account_number':
            _numberError = e.message;
          case 'bank_account_name':
            _nameError = e.message;
          default:
            _error = e.message;
        }
      });
    } on FormatException catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _error = refusalMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(bankAccountProvider);
    final page = state.value;
    if (page == null) {
      return SettingsPage(
        title: 'Bank account',
        children: [
          if (state.hasError)
            _Failed(onRetry: () => ref.invalidate(bankAccountProvider))
          else
            const Padding(
              padding: EdgeInsets.only(top: HiCoachShape.space40),
              child: Center(child: HcWaiting()),
            ),
        ],
      );
    }

    final current = page.currentLine;
    final chosen = page.banks.where((b) => b.code == _bank).firstOrNull;
    final hint = chosen == null
        ? null
        : '${chosen.name} account numbers have ${chosen.digitsLine}.';
    return SettingsPage(
      title: 'Bank account',
      line: 'Your withdrawals are paid into it on Sundays.',
      action: page.canSave
          ? FilledButton(
              key: const ValueKey('bank-account-save'),
              onPressed: _busy ? null : () => _save(page),
              child: _busy
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: c.ink,
                      ),
                    )
                  : const Text('Save'),
            )
          : null,
      children: [
        if (current != null) ...[
          HcList(
            children: [
              HcListRow(
                icon: Symbols.account_balance_rounded,
                title: current,
                sub: 'Where your withdrawals go now',
              ),
            ],
          ),
          const SizedBox(height: HiCoachShape.space24),
        ],
        if (!page.canSave)
          Text(
            "Bank accounts can't be added here yet.",
            style: HiCoachText.bodyText.copyWith(color: c.grey),
          )
        else ...[
          if (current != null) ...[
            Text(
              'Change to another account',
              style: HiCoachText.bodyStrong.copyWith(color: c.ink),
            ),
            const SizedBox(height: HiCoachShape.space12),
          ],
          Text('Bank', style: HiCoachText.label.copyWith(color: c.ink)),
          const SizedBox(height: 6),
          BoxErrorSaid(
            _bankError,
            // Flutter's dropdown doesn't say when it is off.
            child: Semantics(
              enabled: !_busy,
              child: DropdownButtonFormField<String>(
                key: const ValueKey('bank-account-bank'),
                initialValue: _bank,
                isExpanded: true,
                iconDisabledColor: c.grey,
                // Rows in the list grow with large text; the box shows one
                // line, smaller if need be ("Choose your" was all of it).
                itemHeight: null,
                hint: const HcWholeText('Choose your bank', style: TextStyle()),
                selectedItemBuilder: (context) => [
                  for (final bank in page.banks)
                    HcWholeText(
                      bank.name,
                      style: HiCoachText.bodyText.copyWith(
                        color: _busy ? c.grey : c.ink,
                      ),
                    ),
                ],
                decoration: InputDecoration(
                  errorText: _bankError,
                  errorMaxLines: 10,
                  errorStyle: HiCoachText.caption.copyWith(
                    color: c.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                items: [
                  for (final bank in page.banks)
                    DropdownMenuItem(value: bank.code, child: Text(bank.name)),
                ],
                onChanged: _busy
                    ? null
                    : (code) => setState(() {
                        _bank = code;
                        _bankError = null;
                      }),
              ),
            ),
          ),
          const SizedBox(height: HiCoachShape.space16),
          HcTextField(
            key: const ValueKey('bank-account-number'),
            label: 'Account number',
            controller: _number,
            enabled: !_busy,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            // The API drops spaces and dashes, so a number copied from a
            // bank statement can be pasted as it is.
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[0-9 -]')),
            ],
            maxLength: 30,
            errorText: _numberError,
          ),
          // Not while the error under the box says the same thing.
          if (hint != null && hint != _numberError) ...[
            const SizedBox(height: HiCoachShape.space8),
            Text(hint, style: HiCoachText.caption.copyWith(color: c.grey)),
          ],
          const SizedBox(height: HiCoachShape.space16),
          HcTextField(
            key: const ValueKey('bank-account-name'),
            label: 'Name on the account',
            controller: _name,
            enabled: !_busy,
            keyboardType: TextInputType.name,
            textCapitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.name],
            textInputAction: TextInputAction.done,
            maxLength: 200,
            errorText: _nameError,
            onSubmitted: (_) {
              if (!_busy) _save(page);
            },
          ),
          const SizedBox(height: HiCoachShape.space8),
          Text(
            'As your bank writes it.',
            style: HiCoachText.caption.copyWith(color: c.grey),
          ),
          if (_error != null) ...[
            const SizedBox(height: HiCoachShape.space16),
            HcRefusal(_error!),
          ],
          const SizedBox(height: HiCoachShape.space24),
          Text(
            page.keptLine,
            style: HiCoachText.caption.copyWith(color: c.grey),
          ),
        ],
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
              "Couldn't load your bank account.",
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
