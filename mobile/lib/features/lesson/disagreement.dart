import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/sheet_answers.dart';
import '../home/home_controller.dart';
import '../schedule/schedule_controller.dart';
import 'disagreement_files.dart';
import 'lesson_controller.dart';
import 'lesson_details.dart';
import 'series_scope_sheet.dart' show SheetGrabber, showLessonSheet;

/// The mark of a disagreement, on the lesson and in the requests.
const disagreementIcon = Symbols.flag_rounded;

/// What each side wrote about a lesson they disagree about, with the photos and
/// PDFs they sent, where it stands, and "Send your side" while the coach can
/// still answer, or adding files to what they sent. Amber while the
/// coach is asked for something, as a request is; quiet otherwise.
class DisagreementSection extends StatelessWidget {
  const DisagreementSection({
    super.key,
    required this.lessonId,
    required this.disagreement,
    required this.form,
  });

  final String lessonId;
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
          lessonId: lessonId,
          disagreement: disagreement,
          asked: form != null,
        ),
        if (form case final form?)
          FilledButton(
            onPressed: () => showDisagreeSheet(context, lessonId, form),
            child: Text(form.label),
          )
        else if (disagreement.addFiles case final files?)
          OutlinedButton(
            onPressed: () => showLessonSheet<void>(
              context,
              (_) => _AddFilesSheet(lessonId: lessonId, form: files),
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
/// on the student's lesson and Report screen. Without [titled] the title is
/// left to the screen's own heading.
class DisagreementBox extends StatelessWidget {
  const DisagreementBox({
    super.key,
    required this.lessonId,
    required this.disagreement,
    required this.asked,
    this.titled = true,
  });

  final String lessonId;
  final DisagreementInfo disagreement;
  final bool asked;
  final bool titled;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: asked ? c.amberSoft : c.paper2,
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
                    lessonId: lessonId,
                    id: file.id,
                    label: file.label,
                    apiPath: file.apiPath,
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Sends a form about the disagreement. The lesson then shows the answer, the
/// requests, Home and Schedule are read again, the sheet closes and [done] is
/// said. Answers what went wrong, or null: once the sheet was closed by hand,
/// what went wrong is said over the page.
Future<String?> _sendAndClose(
  State sheet,
  String lessonId,
  Future<Map<String, dynamic>> Function(ApiClient api) send, {
  required String done,
}) async {
  final messenger = ScaffoldMessenger.of(sheet.context);
  final container = ProviderScope.containerOf(sheet.context);
  String? wrong(String message) =>
      saidOnceClosed(sheet, messenger, message) ? null : message;
  final LessonDetails details;
  try {
    details = LessonDetails.fromJson(
      await send(container.read(apiClientProvider)),
    );
  } on ApiError catch (e) {
    return e.status == 401 ? null : wrong(e.message);
  } on FormatException {
    return wrong('The server sent something the app does not understand.');
  }
  container.read(lessonDetailsProvider(lessonId).notifier).replace(details);
  container
    ..invalidate(requestsProvider)
    ..invalidate(scheduleProvider)
    ..invalidate(homeControllerProvider);
  if (sheet.mounted) closeLessonSheet<void>(sheet.context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(done)));
  return null;
}

/// The form: what sending does, the words, and Send. Once sent the lesson
/// shows them, and the requests, Home and Schedule are read again.
Future<void> showDisagreeSheet(
  BuildContext context,
  String lessonId,
  DisagreeForm form,
) => showLessonSheet<void>(
  context,
  (_) => _DisagreeSheet(lessonId: lessonId, form: form),
);

class _DisagreeSheet extends ConsumerStatefulWidget {
  const _DisagreeSheet({required this.lessonId, required this.form});

  final String lessonId;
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
      widget.lessonId,
      (api) => api.post(
        '/api/v1/coach/lessons/${widget.lessonId}/disagreement',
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
              maxLength: form.maxLength,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
            ),
            if (form.files case final files?)
              AddFilesField(
                lessonId: widget.lessonId,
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

/// Adding photos and PDFs to what the coach has sent, until HiCoach decides.
class _AddFilesSheet extends StatefulWidget {
  const _AddFilesSheet({required this.lessonId, required this.form});

  final String lessonId;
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
      widget.lessonId,
      (api) => api.put(
        disagreementFilesPath(widget.lessonId),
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
              lessonId: widget.lessonId,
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
