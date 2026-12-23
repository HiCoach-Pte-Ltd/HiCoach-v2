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
import '../../core/sharing/sharing.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/page_list.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import '../setup/setup_controller.dart';
import '../setup/setup_steps_card.dart' show setupStepAction, setupStepRoute;
import 'link_models.dart';

/// The Invite list as the API last said. Dropped when the screen is left.
final inviteListProvider =
    AsyncNotifierProvider.autoDispose<InviteController, InviteList>(
      InviteController.new,
    );

class InviteController extends AsyncNotifier<InviteList> {
  @override
  Future<InviteList> build() async => InviteList.fromJson(
    await ref.watch(apiClientProvider).get('/api/v1/coach/invited_students'),
  );

  /// Adds a student; the API answers the whole list. Throws an [ApiError]
  /// with the API's sentence when the name or number isn't right.
  Future<void> add(String name, String mobile) async {
    final first = state.value?.students.isEmpty ?? true;
    final json = await ref
        .read(apiClientProvider)
        .post(
          '/api/v1/coach/invited_students',
          body: {'name': name, 'mobile': mobile},
        );
    state = AsyncData(InviteList.fromJson(json));
    // The first student added finishes the set-up path's Invite step.
    if (first) setupChanged(ref);
  }

  /// The coach sent the WhatsApp message.
  Future<void> sent(String id) async {
    final json = await ref
        .read(apiClientProvider)
        .post('/api/v1/coach/invited_students/$id/sent');
    state = AsyncData(InviteList.fromJson(json));
  }

  Future<void> remove(String id) async {
    await ref
        .read(apiClientProvider)
        .delete('/api/v1/coach/invited_students/$id');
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

  Future<void> _add() async {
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
    try {
      await keepUntilDone(
        context,
        inviteListProvider,
        () => list.add(name, mobile),
      );
      if (!mounted) return;
      _name.clear();
      _mobile.clear();
    } on ApiError catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _addError = e.message);
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  /// Adds every contact picked, also when the coach leaves before the last.
  Future<void> _fromContacts() async {
    final messenger = ScaffoldMessenger.of(context);
    final list = ref.read(inviteListProvider.notifier);
    final contacts = ref.read(contactsPickerProvider);
    await keepUntilDone(context, inviteListProvider, () async {
      for (final contact in await contacts.pick()) {
        try {
          await list.add(contact.name, contact.mobile);
        } on ApiError catch (e) {
          // Signed out: nothing after this one can be added either.
          if (e.status == 401) return;
          final said = '${contact.name}: ${e.message}';
          stillOpen(this)
              ? setState(() => _addError = said)
              : _say(messenger, said);
        }
      }
    });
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
    } on ApiError catch (e) {
      if (e.status != 401) _say(messenger, e.message);
    }
  }

  void _say(ScaffoldMessengerState messenger, String text) =>
      messenger.showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final list = ref.watch(inviteListProvider);
    final value = list.value;
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                HiCoachShape.space8,
                HiCoachShape.space4,
                HiCoachShape.space8,
                0,
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 64,
                    child: IconButton(
                      tooltip: 'Back',
                      onPressed: _leave,
                      icon: Icon(Symbols.chevron_left_rounded, color: c.ink),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      'Your booking page',
                      textAlign: TextAlign.center,
                      style: HiCoachText.label.copyWith(color: c.grey),
                    ),
                  ),
                  // As wide as its word needs: in a fixed 64 "Done" broke
                  // onto two lines.
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 64),
                    child: TextButton(
                      onPressed: _leave,
                      child: const Text('Done', softWrap: false),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: value != null
                  ? _body(context, value)
                  : list.hasError
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        spacing: HiCoachShape.space16,
                        children: [
                          Text(
                            "Couldn't load your invite list.",
                            style: HiCoachText.bodyStrong.copyWith(
                              color: c.ink,
                            ),
                          ),
                          OutlinedButton(
                            onPressed: () => ref.invalidate(inviteListProvider),
                            child: const Text('Try again'),
                          ),
                        ],
                      ),
                    )
                  : Center(
                      child: CircularProgressIndicator(color: c.emerald700),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, InviteList list) {
    final c = context.colors;
    final picker = ref.watch(contactsPickerProvider);
    final students = list.students;
    final example = students.isEmpty ? null : students.first.message;
    return HcPageList(
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space8,
        HiCoachShape.space20,
        HiCoachShape.space24,
      ),
      children: [
        Column(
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
                  child: Text(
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
              Text(
                _addError!,
                style: HiCoachText.label.copyWith(color: c.danger),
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
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Ready to invite',
                      style: HiCoachText.title2.copyWith(color: c.ink),
                    ),
                  ),
                  Text(
                    list.sentCount == 0
                        ? '${students.length} '
                              '${students.length == 1 ? 'student' : 'students'}'
                        : '${list.sentCount} of ${students.length} sent',
                    style: HiCoachText.label.copyWith(color: c.grey),
                  ),
                ],
              ),
              for (final s in students)
                _InviteRow(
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
        ),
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
            'Your booking page',
            style: HiCoachText.label.copyWith(color: c.grey),
          ),
          Text(
            page.shown,
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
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
                  await sharing.copy(page.url);
                  unawaited(markInviteDone(ref));
                  messenger.showSnackBar(
                    const SnackBar(content: Text('Address copied')),
                  );
                },
                icon: const Icon(Symbols.content_copy_rounded, size: 18),
                label: const Text('Copy'),
              ),
              TextButton.icon(
                onPressed: () {
                  unawaited(sharing.share(page.message));
                  unawaited(markInviteDone(ref));
                },
                icon: const Icon(Symbols.ios_share_rounded, size: 18),
                label: const Text('Share'),
              ),
              TextButton.icon(
                onPressed: () => showLessonSheet<void>(
                  context,
                  (_) => _ChangeAddressSheet(page: page),
                ),
                icon: const Icon(Symbols.edit_rounded, size: 18),
                label: const Text('Change'),
              ),
            ],
          ),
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
    } on ApiError catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space24 + MediaQuery.viewInsetsOf(context).bottom,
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
              label: const Text('Sent on WhatsApp'),
            )
          else
            FilledButton(
              onPressed: onSend,
              child: const Text('Send on WhatsApp'),
            ),
        ],
      ),
    );
  }
}
