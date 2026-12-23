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
import '../../core/widgets/avatar.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/page_list.dart';
import 'chat_controller.dart';
import 'chat_models.dart';

/// "New message": the coach picks who to write to, from the people who have
/// a lesson, a lesson link or a class place with them (docs/requirements.md,
/// "Chat, 8 Dec 2026"). Picking someone opens their chat in this screen's
/// place, so Back from the chat returns to Messages.
class NewChatScreen extends ConsumerStatefulWidget {
  const NewChatScreen({super.key});

  @override
  ConsumerState<NewChatScreen> createState() => _NewChatScreenState();
}

class _NewChatScreenState extends ConsumerState<NewChatScreen> {
  final _search = TextEditingController();
  Timer? _searchTimer;
  String _query = '';
  bool _opening = false;

  @override
  void dispose() {
    _searchTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _searchSoon(String text) {
    _searchTimer?.cancel();
    _searchTimer = Timer(
      const Duration(milliseconds: 300),
      () => setState(() => _query = text.trim()),
    );
  }

  Future<void> _open(ChatPerson person) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final id =
          person.chatId ??
          await openChat(ref.read(apiClientProvider), personId: person.id);
      if (mounted) context.pushReplacement(Routes.chat(id));
    } on ApiError catch (e) {
      _say(e.message);
    } on FormatException {
      _say('The server sent something the app does not understand.');
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final people = ref.watch(chatPeopleProvider(_query));
    final found = people.value;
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
              child: Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  tooltip: 'Back',
                  onPressed: () => context.canPop()
                      ? context.pop()
                      : context.go(Routes.messages),
                  icon: Icon(Symbols.chevron_left_rounded, color: c.ink),
                ),
              ),
            ),
            Expanded(
              child: HcPageList(
                padding: const EdgeInsets.fromLTRB(
                  HiCoachShape.space20,
                  HiCoachShape.space8,
                  HiCoachShape.space20,
                  HiCoachShape.space32,
                ),
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'New message',
                      style: HiCoachText.title1.copyWith(color: c.ink),
                    ),
                  ),
                  const SizedBox(height: HiCoachShape.space16),
                  HcTextField(
                    label: 'Find a student or parent',
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    textCapitalization: TextCapitalization.words,
                    maxLength: 60,
                    onChanged: _searchSoon,
                  ),
                  const SizedBox(height: HiCoachShape.space16),
                  if (found == null && people.hasError)
                    Text(
                      "Couldn't load your students. Check your connection "
                      'and try again.',
                      style: HiCoachText.bodyText.copyWith(color: c.grey),
                    )
                  else if (found == null)
                    Padding(
                      padding: const EdgeInsets.all(HiCoachShape.space24),
                      child: Center(
                        child: CircularProgressIndicator(color: c.emerald700),
                      ),
                    )
                  else if (found.isEmpty)
                    Text(
                      _query.isEmpty
                          ? 'You can write to a student once they have a '
                                'lesson, a lesson link or a package with you.'
                          : 'Nobody with that name has a lesson or a package '
                                'with you.',
                      style: HiCoachText.bodyText.copyWith(color: c.grey),
                    )
                  else
                    HcList(
                      children: [
                        for (final person in found)
                          HcListRow(
                            key: ValueKey('person-${person.id}'),
                            lead: HcAvatar(name: person.name, photoUrl: null),
                            title: person.name,
                            sub: person.line,
                            onTap: _opening ? null : () => _open(person),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the chat with whoever pays for a lesson ("Message" on the lesson),
/// in this screen's place, so Back from the chat returns to the lesson.
class ChatFromLessonScreen extends ConsumerStatefulWidget {
  const ChatFromLessonScreen({super.key, required this.lessonId, this.draft});

  final String lessonId;

  /// Words to put in the chat's message box, for the coach to change or send.
  final String? draft;

  @override
  ConsumerState<ChatFromLessonScreen> createState() =>
      _ChatFromLessonScreenState();
}

class _ChatFromLessonScreenState extends ConsumerState<ChatFromLessonScreen> {
  String? _error;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    // Trying again: back to the spinner.
    if (_error != null) setState(() => _error = null);
    try {
      final id = await openChat(
        ref.read(apiClientProvider),
        lessonId: widget.lessonId,
      );
      if (mounted) {
        context.pushReplacement(Routes.chat(id), extra: widget.draft);
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FormatException {
      if (mounted) {
        setState(
          () =>
              _error = 'The server sent something the app does not understand.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final error = _error;
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Center(
          child: error == null
              ? CircularProgressIndicator(color: c.emerald700)
              : Padding(
                  padding: const EdgeInsets.all(HiCoachShape.margin),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        error,
                        textAlign: TextAlign.center,
                        style: HiCoachText.bodyText.copyWith(color: c.ink),
                      ),
                      const SizedBox(height: HiCoachShape.space16),
                      OutlinedButton(
                        onPressed: _open,
                        child: const Text('Try again'),
                      ),
                      TextButton(
                        onPressed: () => context.canPop()
                            ? context.pop()
                            : context.go(Routes.messages),
                        child: const Text('Go back'),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
