import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/left_early.dart';
import '../home/home_controller.dart';
import '../schedule/schedule_controller.dart';
import 'disagreement_files.dart';
import 'lesson_controller.dart';
import 'lesson_details.dart';
import 'series_scope_sheet.dart' show SheetGrabber, showLessonSheet;

/// The mark of a disagreement, on the lesson and in the requests.
const disagreementIcon = Symbols.flag_rounded;

/// What the coach disagrees about: a lesson, or one student's place in a group
/// class. [path] takes the words, and the files under it
/// (docs/api/README.md, "Photos and PDFs on a disagreement"); [show] puts what
/// the API answered on the screen it was sent from.
class DisagreedAbout {
  const DisagreedAbout({required this.path, required this.show});

  DisagreedAbout.lesson(String id)
    : path = '/api/v1/coach/lessons/$id/disagreement',
      show = ((container, answer) => container
          .read(lessonDetailsProvider(id).notifier)
          .replace(LessonDetails.fromJson(answer)));

  final String path;
  final void Function(ProviderContainer container, Map<String, dynamic> answer)
  show;

  String get filesPath => '$path/files';
}

/// What each side wrote about a lesson they disagree about, with the photos and
/// PDFs they sent, where it stands, and "Send your side" while the coach can
/// still answer, or adding files to what they sent. Amber while the
/// coach is asked for something, as a request is; quiet otherwise.
class DisagreementSection extends StatelessWidget {
  const DisagreementSection({
    super.key,
    required this.about,
    required this.disagreement,
    required this.form,
  });

  final DisagreedAbout about;
  final DisagreementInfo disagreement;
  final DisagreeForm? form;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey('disagreement'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        DisagreementBox(
          filesPath: about.filesPath,
          disagreement: disagreement,
          asked: form != null,
        ),
        if (form case final form?)
          FilledButton(
            onPressed: () => showDisagreeSheet(context, about, form),
            child: Text(form.label),
          )
        else if (disagreement.addFiles case final files?)
          OutlinedButton(
            onPressed: () => showLessonSheet<void>(
              context,
              (_) => _AddFilesSheet(about: about, form: files),
            ),
            child: Text(files.label),
          ),
      ],
    );
  }
}

/// The disagreement's title, where it stands, and what each side wrote with
/// the files each sent, each opening when tapped. Amber while the reader is
/// [asked] for their side; quiet otherwise. Shown on the coach's lesson and
/// on the student's lesson and Report screen, and for a class on the same
/// ones. Without [titled] the title is left to the screen's own heading.
class DisagreementBox extends StatelessWidget {
  const DisagreementBox({
    super.key,
    required this.filesPath,
    required this.disagreement,
    required this.asked,
    this.titled = true,
  });

  /// Where a file's link is asked for, by its id.
  final String filesPath;
  final DisagreementInfo disagreement;
  final bool asked;
  final bool titled;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: asked ? c.amberSoft : c.paper,
        border: Border.all(color: asked ? c.amber : c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [
          if (titled) HcSectionLabel(disagreement.title),
          Text(
            disagreement.line,
            style: HiCoachText.label.copyWith(
              color: c.ink,
              fontWeight: FontWeight.w600,
            ),
          ),
          for (final message in disagreement.messages)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  message.label,
                  style: HiCoachText.caption.copyWith(color: c.ink),
                ),
                Text(
                  message.text,
                  style: HiCoachText.label.copyWith(color: c.ink),
                ),
                for (final file in message.files)
                  SentFileLink(
                    label: file.label,
                    apiPath: file.apiPath ?? '$filesPath/${file.id}',
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Sends a form about the disagreement. The lesson or class then shows the
/// answer, the requests, Home and Schedule are read again, the sheet closes
/// and [done] is said. Answers what went wrong, for [sheet] to say while it is
/// open, or null.
Future<String?> _sendAndClose(
  State sheet,
  DisagreedAbout about,
  Future<Map<String, dynamic>> Function(ApiClient api) send, {
  required String done,
}) async {
  final context = sheet.context;
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context);
  try {
    about.show(container, await send(container.read(apiClientProvider)));
  } on Object catch (e) {
    return saidOnceClosed(sheet, messenger, e) ? null : refusalMessage(e);
  }
  container
    ..invalidate(requestsProvider)
    ..invalidate(scheduleProvider)
    ..invalidate(homeControllerProvider);
  if (context.mounted) closeLessonSheet<void>(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(done)));
  return null;
}

/// The form: what sending does, the words, and Send. Once sent the lesson or
/// class shows them, and the requests, Home and Schedule are read again.
Future<void> showDisagreeSheet(
  BuildContext context,
  DisagreedAbout about,
  DisagreeForm form,
) => showLessonSheet<void>(
  context,
  (_) => _DisagreeSheet(about: about, form: form),
);

class _DisagreeSheet extends ConsumerStatefulWidget {
  const _DisagreeSheet({required this.about, required this.form});

  final DisagreedAbout about;
  final DisagreeForm form;

  @override
  ConsumerState<_DisagreeSheet> createState() => _DisagreeSheetState();
}

class _DisagreeSheetState extends ConsumerState<_DisagreeSheet> {
  final _text = TextEditingController();

  /// The words are on their way: Send is off until they land, and while a
  /// file is still uploading.
  bool _sending = false;
  bool _uploading = false;
  List<ArrivedFile> _files = const [];
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Say what happened.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final error = await _sendAndClose(
      this,
      widget.about,
      (api) => api.post(
        widget.about.path,
        body: {
          'text': text,
          if (_files.isNotEmpty) 'file_ids': [for (final f in _files) f.id],
        },
      ),
      done: 'Sent. HiCoach looks into it.',
    );
    if (mounted) {
      setState(() {
        _sending = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final form = widget.form;
    return SafeArea(
      child: SingleChildScrollView(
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
            Semantics(
              header: true,
              child: Text(
                form.title,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            for (final line in form.lines)
              Text(line, style: HiCoachText.bodyText.copyWith(color: c.grey)),
            HcTextField(
              label: form.field,
              controller: _text,
              enabled: !_sending,
              maxLength: form.maxLength,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
            ),
            if (form.files case final files?)
              AddFilesField(
                uploadPath: widget.about.filesPath,
                form: files,
                title: 'Photos or PDFs, if you have any',
                enabled: !_sending,
                onChanged: (files, {required uploading}) => setState(() {
                  _files = files;
                  _uploading = uploading;
                }),
              ),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: HiCoachText.label.copyWith(color: c.danger),
                ),
              ),
            FilledButton(
              onPressed: _sending || _uploading ? null : _send,
              child: Text(_sending ? 'Sending…' : 'Send'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).maybePop(),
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

/// Adding photos and PDFs to what the coach has sent, until HiCoach decides.
class _AddFilesSheet extends StatefulWidget {
  const _AddFilesSheet({required this.about, required this.form});

  final DisagreedAbout about;
  final AddFilesForm form;

  @override
  State<_AddFilesSheet> createState() => _AddFilesSheetState();
}

class _AddFilesSheetState extends State<_AddFilesSheet> {
  List<ArrivedFile> _files = const [];
  bool _uploading = false;
  bool _sending = false;
  String? _error;

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final error = await _sendAndClose(
      this,
      widget.about,
      (api) => api.put(
        widget.about.filesPath,
        body: {
          'file_ids': [for (final f in _files) f.id],
        },
      ),
      done: 'Added. HiCoach sees them too.',
    );
    if (mounted) {
      setState(() {
        _sending = false;
        _error = error;
      });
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
            Semantics(
              header: true,
              child: Text(
                widget.form.label,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            AddFilesField(
              uploadPath: widget.about.filesPath,
              form: widget.form,
              title: 'Your files',
              enabled: !_sending,
              onChanged: (files, {required uploading}) => setState(() {
                _files = files;
                _uploading = uploading;
              }),
            ),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: HiCoachText.label.copyWith(color: c.danger),
                ),
              ),
            FilledButton(
              onPressed: _sending || _uploading || _files.isEmpty
                  ? null
                  : _send,
              child: Text(_sending ? 'Sending…' : 'Send'),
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
