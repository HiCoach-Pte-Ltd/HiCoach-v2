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
import '../../core/format/sg_format.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/radio_row.dart';
import '../../core/widgets/refusal.dart';
import '../links/link_form_widgets.dart';
import '../links/link_models.dart';
import '../links/share_link_sheet.dart';
import '../settings/rates_screen.dart' show SettingsPage;
import '../setup/setup_scaffold.dart' show SetupLoading;
import 'package_controller.dart';
import 'package_models.dart';

/// "Send a package" from Packages in Settings: [SendPackageForm] on a page
/// of its own, which closes once the link is made.
class SendPackageScreen extends StatelessWidget {
  const SendPackageScreen({super.key, this.learnerId, this.payerId});

  /// The student chosen to begin with, when opened from their lesson.
  final String? learnerId;
  final String? payerId;

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: 'Send a package',
    line:
        'Your student opens the link, signs in and buys it. The credit is '
        'theirs at once.',
    children: [
      SendPackageForm(
        learnerId: learnerId,
        payerId: payerId,
        onSent: () => context.canPop()
            ? context.pop()
            : context.go(Routes.settingsPackages),
      ),
    ],
  );
}

/// Sends one of the coach's packages to a student as a link (spec, "Payment
/// links"): who it's for, which package, then "Share the link". The link
/// shows the package's price as it is when the student opens it. It is the
/// "Package" choice on New lesson, and "Send a package" in Packages.
class SendPackageForm extends ConsumerStatefulWidget {
  const SendPackageForm({
    super.key,
    this.header = false,
    this.onSent,
    this.learnerId,
    this.payerId,
  });

  /// One of the coach's students to choose to begin with (the learner and
  /// who pays for them); the coach can still pick someone else.
  final String? learnerId;
  final String? payerId;

  /// Whether the form says what it is ("Send a package link") at its top.
  final bool header;

  /// Called once the link is made and "Share the link" has closed.
  final VoidCallback? onSent;

  @override
  ConsumerState<SendPackageForm> createState() => _SendPackageFormState();
}

class _SendPackageFormState extends ConsumerState<SendPackageForm> {
  final _query = TextEditingController();

  AsyncValue<List<StudentOption>> _students = const AsyncLoading();
  StudentOption? _chosen;
  bool _newStudent = false;
  String? _packageId;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadStudents();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _loadStudents() async {
    setState(() => _students = const AsyncLoading());
    try {
      final json = await ref
          .read(apiClientProvider)
          .get('/api/v1/coach/students');
      if (!mounted) return;
      final students = StudentOption.listFromJson(json);
      setState(() {
        _students = AsyncData(students);
        if (_chosen == null && !_newStudent) {
          _chosen = students
              .where(
                (s) =>
                    s.learnerId == widget.learnerId &&
                    s.payerId == widget.payerId,
              )
              .firstOrNull;
        }
      });
    } on ApiError catch (e, s) {
      if (mounted) setState(() => _students = AsyncError(e, s));
    } on FormatException catch (e, s) {
      if (mounted) setState(() => _students = AsyncError(e, s));
    }
  }

  /// The students whose name, or whose child's name, has the words typed.
  List<StudentOption> _matching(List<StudentOption> all) {
    final words = _query.text.trim().toLowerCase();
    if (words.isEmpty) return all;
    return [
      for (final s in all)
        if (s.name.toLowerCase().contains(words) ||
            s.learnerName.toLowerCase().contains(words))
          s,
    ];
  }

  Future<void> _send(CoachPackage? package) async {
    final chosen = _chosen;
    if (chosen == null && !_newStudent) {
      setState(() => _error = 'Choose the student.');
      return;
    }
    if (package == null) {
      setState(() => _error = 'Choose the package.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    // For a coach who leaves before the answer: they are told where they are.
    final messenger = ScaffoldMessenger.of(context);
    try {
      final sent = await ref
          .read(packagesProvider.notifier)
          .sendLink(
            packageId: package.id,
            learnerId: chosen?.learnerId,
            payerId: chosen?.payerId,
          );
      if (!mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Your package link is ready. Open it under Links sent, in '
              'Packages, to share it.',
            ),
          ),
        );
        return;
      }
      final share = sent.share;
      if (share != null) {
        await showShareLinkSheet(
          context,
          share,
          recipient: chosen?.name.trim().split(' ').first,
        );
      }
      if (!mounted) return;
      setState(() {
        _chosen = null;
        _newStudent = false;
      });
      widget.onSent?.call();
    } on ApiError catch (e) {
      if (e.status != 401) _failed(messenger, e.message);
    } on FormatException {
      _failed(
        messenger,
        'The server sent something the app does not understand.',
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// Says what went wrong: over the button, or in a snackbar once the coach
  /// has left the form.
  void _failed(ScaffoldMessengerState messenger, String message) {
    if (mounted) {
      setState(() => _error = message);
    } else {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(packagesProvider);
    final data = state.value;
    if (data == null) {
      return SetupLoading(
        error: state.error,
        onRetry: () => ref.invalidate(packagesProvider),
      );
    }
    final onOffer = [
      for (final p in data.packages)
        if (!p.paused) p,
    ];
    final header = Semantics(
      header: true,
      child: Text(
        'Send a package link',
        style: HiCoachText.title1.copyWith(color: c.ink),
      ),
    );
    if (onOffer.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space16,
        children: [
          if (widget.header) header,
          Text(
            data.packages.isEmpty
                ? 'You have no packages yet. Add one in Packages, then send '
                      'it to a student.'
                : 'Your packages are paused. Put one back on offer in '
                      'Packages, then send it to a student.',
            style: HiCoachText.bodyText.copyWith(color: c.ink),
          ),
          OutlinedButton(
            onPressed: () => context.push(Routes.settingsPackages),
            child: const Text('Open Packages'),
          ),
        ],
      );
    }
    final picked =
        onOffer.where((p) => p.id == _packageId).firstOrNull ??
        (onOffer.length == 1 ? onOffer.single : null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space20,
      children: [
        if (widget.header) header,
        LinkSection(title: 'Student', children: _studentPicker(context)),
        LinkSection(
          title: 'Package',
          children: [
            HcRadioList(
              label: 'Package',
              children: [
                for (final p in onOffer)
                  HcRadioRow(
                    key: ValueKey('send-package-${p.id}'),
                    label: '${p.title} · ${SgFormat.money(p.priceCents)}',
                    selected: picked?.id == p.id,
                    onTap: () => setState(() {
                      _packageId = p.id;
                      _error = null;
                    }),
                  ),
              ],
            ),
          ],
        ),
        if (_error != null) HcRefusal(_error!),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space8,
          children: [
            FilledButton.icon(
              key: const ValueKey('send-package'),
              onPressed: _sending ? null : () => _send(picked),
              icon: const Icon(Symbols.send_rounded, size: 18),
              label: Text(_sending ? 'Sending…' : 'Send package link'),
            ),
            Text(
              'Next, choose where to send it, such as WhatsApp. They see '
              'the price when they open the link.',
              textAlign: TextAlign.center,
              style: HiCoachText.caption.copyWith(color: c.grey),
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _studentPicker(BuildContext context) {
    final c = context.colors;
    final students = _students;
    final all = students.value ?? const <StudentOption>[];
    final chosen = _chosen;
    final matching = _matching(all);
    final shown = matching.take(studentsShown).toList();
    final listLine = students.hasValue
        ? studentListLine(found: matching.length, name: _query.text)
        : null;
    // The student picked stays on the list whatever is typed.
    final chosenAbove = chosen != null && !shown.contains(chosen);
    return [
      if (all.length > studentsShown)
        HcTextField(
          key: const ValueKey('send-student-search'),
          label: 'Search your students',
          controller: _query,
          onChanged: (_) => setState(() {}),
        ),
      if (students.isLoading)
        const LinearProgressIndicator()
      else if (students.hasError)
        Row(
          children: [
            Expanded(
              child: Text(
                "Couldn't load your students.",
                style: HiCoachText.label.copyWith(color: c.danger),
              ),
            ),
            TextButton(
              onPressed: _loadStudents,
              child: const Text('Try again'),
            ),
          ],
        ),
      if (listLine != null)
        Text(listLine, style: HiCoachText.caption.copyWith(color: c.grey)),
      HcRadioList(
        label: 'Student',
        children: [
          if (chosenAbove) _studentRow(chosen, selected: true),
          for (final s in shown) _studentRow(s, selected: identical(s, chosen)),
          HcRadioRow(
            key: const ValueKey('send-student-new'),
            label: 'New student',
            selected: _newStudent,
            onTap: () => setState(() {
              _chosen = null;
              _newStudent = true;
              _error = null;
            }),
          ),
        ],
      ),
      if (_newStudent)
        Text(
          'No account yet. Whoever opens the link first signs in and buys '
          'it, so send it to them alone.',
          style: HiCoachText.caption.copyWith(color: c.grey),
        ),
    ];
  }

  Widget _studentRow(StudentOption s, {required bool selected}) => HcRadioRow(
    key: ValueKey('send-student-${s.learnerId}'),
    label: s.line == null ? s.name : '${s.name} · ${s.line}',
    selected: selected,
    onTap: () => setState(() {
      _chosen = s;
      _newStudent = false;
      _error = null;
    }),
  );
}
