import 'dart:async';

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
import '../../core/api/send_once.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/refusal.dart' show bringIntoView;
import '../../core/widgets/told.dart';
import '../../core/widgets/typed_text.dart';
import '../../core/widgets/whole_text.dart';
import '../../core/widgets/label_and_value.dart';
import '../../core/widgets/waiting.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import '../settings/settings_controller.dart';
import '../settings/settings_sheets.dart' show PickTripsStart;
import '../setup/setup_controller.dart';
import '../setup/setup_steps_card.dart' show setupStepAction, setupStepRoute;
import 'link_models.dart';

/// The Invite list as the API last said. Dropped when the screen is left.
final inviteListProvider =
    AsyncNotifierProvider.autoDispose<InviteController, InviteList>(
      InviteController.new,
    );

class InviteController extends AsyncNotifier<InviteList> {
  final _once = SendOnce();

  @override
  Future<InviteList> build() async => InviteList.fromJson(
    await ref.watch(apiClientProvider).get('/api/v1/coach/invited_students'),
  );

  /// Adds a student; the API answers the whole list. Throws an [ApiError]
  /// with the API's sentence when the name or number isn't right.
  Future<void> add(String name, String mobile) async {
    final noneSent = _noneSent;
    final api = ref.read(apiClientProvider);
    Future<Set<String>> show(Future<Map<String, dynamic>> answer) async {
      final list = InviteList.fromJson(await answer);
      if (ref.mounted) state = AsyncData(list);
      return {for (final s in list.students) s.id};
    }

    const path = '/api/v1/coach/invited_students';
    await _once(
      '$mobile $name',
      before: switch (state.value) {
        final shown? => {for (final s in shown.students) s.id},
        null => null,
      },
      now: () => show(api.get(path)),
      send: () => show(api.post(path, body: {'name': name, 'mobile': mobile})),
    );
    // The set-up path's Invite step counts those not sent yet.
    if (noneSent && ref.mounted) setupChanged(ref);
  }

  bool get _noneSent => (state.value?.sentCount ?? 0) == 0;

  /// The coach sent the WhatsApp message.
  Future<void> sent(String id) async {
    final noneSent = _noneSent;
    final json = await ref
        .read(apiClientProvider)
        .post('/api/v1/coach/invited_students/$id/sent');
    if (!ref.mounted) return;
    state = AsyncData(InviteList.fromJson(json));
    // The first one sent finishes the set-up path's Invite step.
    if (noneSent) setupChanged(ref);
  }

  Future<void> remove(String id) async {
    try {
      await ref
          .read(apiClientProvider)
          .delete('/api/v1/coach/invited_students/$id');
    } on ApiError catch (e) {
      // Removed by a press whose answer was lost: it only leaves the list.
      if (e.code != 'invite_not_found') rethrow;
    }
    final list = state.value;
    if (list == null) return;
    state = AsyncData(
      InviteList(
        bookingPage: list.bookingPage,
        students: [
          for (final s in list.students)
            if (s.id != id) s,
        ],
        sentCount: list.students.where((s) => s.id != id && s.sent).length,
      ),
    );
    if (_noneSent) setupChanged(ref);
  }

  /// Changes the booking page address; answers the new page. Throws an
  /// [ApiError] when the address isn't allowed or is taken.
  Future<BookingPage> changeAddress(String slug) async {
    final page = BookingPage.fromJson(
      await ref
          .read(apiClientProvider)
          .patch('/api/v1/coach/booking_page', body: {'slug': slug}),
    );
    ref.invalidateSelf();
    return page;
  }
}

/// Invite (design/canvas/project/Invite-students and Invite-share): the
/// booking page address to copy, share or change; the students to invite,
/// typed or (where the browser allows) picked from contacts; and "Send on
/// WhatsApp", which opens that student's chat with the message ready.
class InviteScreen extends ConsumerStatefulWidget {
  const InviteScreen({super.key, this.tabIndex = 0});

  final int tabIndex;

  @override
  ConsumerState<InviteScreen> createState() => _InviteScreenState();
}

class _InviteScreenState extends ConsumerState<InviteScreen> {
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  final _firstRow = GlobalKey();
  bool _adding = false;
  String? _addError;

  @override
  void dispose() {
    _name.dispose();
    _mobile.dispose();
    super.dispose();
  }

  void _leave() => context.canPop()
      ? context.pop()
      : context.go(Routes.forTab(widget.tabIndex));

  /// The coach is putting it right: what Add student said no longer holds.
  void _typed(String _) {
    if (_addError != null) setState(() => _addError = null);
  }

  bool get _noneYet =>
      ref.read(inviteListProvider).value?.students.isEmpty ?? true;

  /// Adding sends nothing, and "Send on WhatsApp" is far below the boxes on
  /// a phone: the first time, the page goes to it.
  void _showFirstRow() {
    FocusScope.of(context).unfocus();
    bringIntoView(() => _firstRow.currentContext);
  }

  Future<void> _add() async {
    // The keyboard's Done asks too, while the button waits.
    if (_adding) return;
    final name = _name.text.trim();
    final mobile = _mobile.text.trim();
    if (name.isEmpty || mobile.isEmpty) {
      setState(() => _addError = 'Type the name and the mobile number.');
      return;
    }
    setState(() {
      _adding = true;
      _addError = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final list = ref.read(inviteListProvider.notifier);
    final first = _noneYet;
    try {
      await keepUntilDone(
        context,
        inviteListProvider,
        () => list.add(name, mobile),
      );
      if (!mounted) return;
      // The next student may be half typed by now.
      if (_name.text.trim() == name) _name.clear();
      if (_mobile.text.trim() == mobile) _mobile.clear();
      if (first) _showFirstRow();
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _addError = refusalMessage(e));
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  /// Adds every contact picked, also when the coach leaves before the last.
  Future<void> _fromContacts() async {
    final messenger = ScaffoldMessenger.of(context);
    final list = ref.read(inviteListProvider.notifier);
    final contacts = ref.read(contactsPickerProvider);
    final still = ref.read(apiClientProvider).samePerson();
    final first = _noneYet;
    await keepUntilDone(context, inviteListProvider, () async {
      for (final contact in await contacts.pick()) {
        try {
          still();
          await list.add(contact.name, contact.mobile);
        } on Object catch (e) {
          // Signed out: nothing after this one can be added either.
          if (e is ApiError && e.status == 401) return;
          final said = '${contact.name}: ${refusalMessage(e)}';
          stillOpen(this)
              ? setState(() => _addError = said)
              : _say(messenger, said);
        }
      }
    });
    if (first && mounted && !_noneYet) _showFirstRow();
  }

  Future<void> _sendOnWhatsApp(InvitedStudent student) =>
      _change((list, messenger) async {
        final opened = await ref
            .read(sharingProvider)
            .open(Uri.parse(student.whatsappUrl));
        if (!opened) return _say(messenger, "Couldn't open WhatsApp.");
        await list.sent(student.id);
      });

  /// Runs a change of the list to its end, also when the coach leaves, and
  /// says why when it is refused.
  Future<void> _change(
    Future<void> Function(
      InviteController list,
      ScaffoldMessengerState messenger,
    )
    change,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final list = ref.read(inviteListProvider.notifier);
    try {
      await keepUntilDone(
        context,
        inviteListProvider,
        () => change(list, messenger),
      );
    } on Object catch (e) {
      if (e is ApiError && e.status == 401) return;
      _say(messenger, refusalMessage(e));
    }
  }

  void _say(ScaffoldMessengerState messenger, String text) =>
      messenger.showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final list = ref.watch(inviteListProvider);
    final value = list.value;
    return HcInnerPage(
      band: HcPageBand(
        onBack: _leave,
        trailing: HcBandButton(
          'Done',
          onPressed: () => TypedText.of(context)?.leave(context, _leave),
        ),
        title: 'Your booking page',
      ),
      fill: value != null
          ? null
          : list.hasError
          ? Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: HiCoachShape.margin,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: HiCoachShape.space16,
                children: [
                  HcTold(
                    child: Text(
                      "Couldn't load your invite list.",
                      textAlign: TextAlign.center,
                      style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                    ),
                  ),
                  OutlinedButton(
                    onPressed: () => ref.invalidate(inviteListProvider),
                    child: const Text('Try again'),
                  ),
                ],
              ),
            )
          : const HcWaiting(),
      children: [if (value != null) _body(context, value)],
    );
  }

  Widget _body(BuildContext context, InviteList list) {
    final c = context.colors;
    final picker = ref.watch(contactsPickerProvider);
    final students = list.students;
    final example = students.isEmpty ? null : students.first.message;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space16,
      children: [
        _BookingPageCard(page: list.bookingPage),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: HiCoachShape.space4,
          children: [
            Semantics(
              header: true,
              child: HcWholeWords(
                'Add your students',
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            Text(
              'Then send each one your booking page from your own WhatsApp.',
              style: HiCoachText.label.copyWith(color: c.grey),
            ),
          ],
        ),
        if (picker.available)
          OutlinedButton.icon(
            onPressed: _fromContacts,
            icon: const Icon(Symbols.contacts_rounded, size: 18),
            label: const Text('Add from contacts'),
          ),
        HcTextField(
          label: 'Name',
          controller: _name,
          maxLength: 80,
          textCapitalization: TextCapitalization.words,
          autofillHints: const [AutofillHints.name],
          onChanged: _typed,
        ),
        HcTextField(
          label: 'Mobile',
          controller: _mobile,
          maxLength: 20,
          keyboardType: TextInputType.phone,
          autofillHints: const [AutofillHints.telephoneNumber],
          onChanged: _typed,
          onSubmitted: (_) => _add(),
        ),
        Text(
          'A Singapore number needs only its 8 digits; +65 is added.',
          style: HiCoachText.caption.copyWith(color: c.grey),
        ),
        if (_addError != null)
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(
              _addError!,
              style: HiCoachText.label.copyWith(color: c.danger),
            ),
          ),
        FilledButton(
          onPressed: _adding ? null : _add,
          child: Text(_adding ? 'Adding…' : 'Add student'),
        ),
        if (example != null) ...[
          Text(
            'Your message. Each student gets it with their own name.',
            style: HiCoachText.label.copyWith(color: c.grey),
          ),
          Container(
            padding: const EdgeInsets.all(HiCoachShape.space16),
            decoration: BoxDecoration(
              color: c.paper,
              border: Border.all(color: c.line),
              borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
            ),
            child: Text(
              example,
              style: HiCoachText.bodyText.copyWith(color: c.ink),
            ),
          ),
        ],
        if (students.isNotEmpty) ...[
          HcLabelAndValue(
            oneStop: false,
            gap: 0,
            label: Text(
              'Ready to invite',
              style: HiCoachText.title2.copyWith(color: c.ink),
            ),
            value: Text(
              list.sentCount == 0
                  ? '${students.length} '
                        '${students.length == 1 ? 'student' : 'students'}'
                  : '${list.sentCount} of ${students.length} sent',
              style: HiCoachText.label.copyWith(color: c.grey),
            ),
          ),
          for (final (i, s) in students.indexed)
            _InviteRow(
              key: i == 0 ? _firstRow : null,
              student: s,
              onSend: () => _sendOnWhatsApp(s),
              onRemove: () => _change((list, _) => list.remove(s.id)),
            ),
          Text(
            'Send on WhatsApp opens that student\'s chat with your message '
            'ready. You can edit it before it goes.',
            style: HiCoachText.caption.copyWith(color: c.grey),
          ),
        ],
      ],
    );
  }
}

class _BookingPageCard extends ConsumerWidget {
  const _BookingPageCard({required this.page});

  final BookingPage page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final sharing = ref.read(sharingProvider);
    final messenger = ScaffoldMessenger.of(context);
    final start = ref.watch(settingsProvider);
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space8,
        children: [
          Text(
            page.shown,
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
          if (page.toBook == null)
            Text(
              'Students see your free times here and ask you for a lesson.',
              style: HiCoachText.label.copyWith(color: c.grey),
            ),
          if (page.findCoachLine case final line?)
            Text(line, style: HiCoachText.label.copyWith(color: c.grey)),
          // Before the coach shares a page nobody can book on.
          if (page.toBook case final toBook?) ...[
            Text(
              toBook.line,
              style: HiCoachText.bodyText.copyWith(color: c.ink),
            ),
            if (setupStepRoute(toBook.step) case final route?)
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: () async {
                    await context.push(Routes.fromSettings(route));
                    ref.invalidate(inviteListProvider);
                  },
                  child: Text(setupStepAction(toBook.step)),
                ),
              ),
          ],
          Wrap(
            spacing: HiCoachShape.space8,
            children: [
              TextButton.icon(
                onPressed: () async {
                  final copied = await copyText(sharing, page.url);
                  if (copied) unawaited(markInviteDone(ref));
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(copied ? 'Address copied.' : copyRefused),
                    ),
                  );
                },
                icon: const Icon(Symbols.content_copy_rounded, size: 18),
                label: const Text(
                  'Copy',
                  semanticsLabel: 'Copy your booking page address',
                ),
              ),
              Builder(
                builder: (button) => TextButton.icon(
                  onPressed: () {
                    unawaited(
                      sharing.share(page.message, origin: placeOf(button)),
                    );
                    unawaited(markInviteDone(ref));
                  },
                  icon: const Icon(Symbols.ios_share_rounded, size: 18),
                  label: const Text(
                    'Share',
                    semanticsLabel: 'Share your booking page',
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () => showLessonSheet<void>(
                  context,
                  (_) => _ChangeAddressSheet(page: page),
                ),
                icon: const Icon(Symbols.edit_rounded, size: 18),
                label: const Text(
                  'Change',
                  semanticsLabel: 'Change your booking page address',
                ),
              ),
            ],
          ),
          // Set-up asks for it nowhere else. Gone once it is picked.
          if (page.toBook == null &&
              start.hasValue &&
              start.value?.tripsStartPlaceId == null) ...[
            const Divider(),
            Text(
              'Students who pick an area see the nearest coaches first. Add '
              'where your trips start.',
              style: HiCoachText.label.copyWith(color: c.grey),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: PickTripsStart(onClosed: () {}),
            ),
          ],
        ],
      ),
    );
  }
}

class _ChangeAddressSheet extends ConsumerStatefulWidget {
  const _ChangeAddressSheet({required this.page});

  final BookingPage page;

  @override
  ConsumerState<_ChangeAddressSheet> createState() =>
      _ChangeAddressSheetState();
}

class _ChangeAddressSheetState extends ConsumerState<_ChangeAddressSheet> {
  late final _slug = TextEditingController(text: widget.page.slug);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _slug.dispose();
    super.dispose();
  }

  String get _base {
    final shown = widget.page.shown;
    return shown.substring(0, shown.length - widget.page.slug.length);
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final list = ref.read(inviteListProvider.notifier);
    try {
      await keepUntilDone(
        context,
        inviteListProvider,
        () => list.changeAddress(_slug.text.trim().toLowerCase()),
      );
      if (mounted) closeLessonSheet<void>(context);
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _error = refusalMessage(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SafeArea(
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
            Text(
              'Change your address',
              style: HiCoachText.title2.copyWith(color: c.ink),
            ),
            HcTextField(
              label: 'Address: $_base…',
              controller: _slug,
              enabled: !_saving,
              maxLength: 30,
              errorText: _error,
              onSubmitted: (_) => _save(),
            ),
            Text(
              'Lowercase letters, numbers and hyphens. Your old address keeps '
              'working and forwards here.',
              style: HiCoachText.caption.copyWith(color: c.grey),
            ),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }
}

class _InviteRow extends StatelessWidget {
  const _InviteRow({
    super.key,
    required this.student,
    required this.onSend,
    required this.onRemove,
  });

  final InvitedStudent student;
  final VoidCallback onSend;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space16,
        HiCoachShape.space12,
        HiCoachShape.space4,
        HiCoachShape.space12,
      ),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      student.name,
                      style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                    ),
                    Text(
                      showMobile(student.mobile),
                      style: HiCoachText.caption.copyWith(color: c.grey),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Remove ${student.name}',
                onPressed: onRemove,
                icon: Icon(Symbols.close_rounded, size: 18, color: c.grey),
              ),
            ],
          ),
          if (student.sent)
            TextButton.icon(
              onPressed: onSend,
              icon: Icon(Symbols.check_rounded, size: 18, color: c.emerald700),
              label: HcWholeWords(
                'Sent on WhatsApp',
                semanticsLabel: 'Sent on WhatsApp to ${student.name}',
              ),
            )
          else
            FilledButton(
              onPressed: onSend,
              child: HcWholeWords(
                'Send on WhatsApp',
                semanticsLabel: 'Send on WhatsApp to ${student.name}',
              ),
            ),
        ],
      ),
    );
  }
}
