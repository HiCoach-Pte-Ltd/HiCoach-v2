import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/page_band.dart';
import '../lesson/disagreement.dart' show DisagreementBox;
import '../lesson/disagreement_files.dart';
import 'student_models.dart';
import 'student_page.dart';
import 'student_providers.dart';
import 'student_report_page.dart';

/// Reporting a problem with lesson [id] (spec, "A student's report
/// (disagreement) in the app's API"), from the lesson's "Report", "Send your
/// side" or "Add photos or PDFs": the coach's words and files first when he
/// wrote first, then the form while the family can write, or what the family
/// wrote with more files to add until HiCoach decides. Files go to the
/// bucket as they are picked, as on the coach's form; Send names those that
/// arrived. Every word but the file buttons' is the API's. Once sent, the
/// lesson's page shows the API's notice and what was written.
///
/// With [placeId] it is about that place of the family's in group class [id],
/// from the class's page, which shows what was written instead.
class StudentDisagreementScreen extends ConsumerStatefulWidget {
  const StudentDisagreementScreen({super.key, required this.id, this.placeId});

  final String id;
  final String? placeId;

  @override
  ConsumerState<StudentDisagreementScreen> createState() =>
      _StudentDisagreementScreenState();
}

/// Refusals said beside the files rather than above the button.
const _aboutFiles = {'file_type', 'file_count', 'file_size', 'media_missing'};

class _StudentDisagreementScreenState
    extends ConsumerState<StudentDisagreementScreen> {
  final _text = TextEditingController();

  /// The files that arrived in the bucket, to name when sending.
  List<ArrivedFile> _files = const [];
  bool _uploading = false;

  /// The words or files are on their way: every button is off until they
  /// land, so a double tap sends once.
  bool _sending = false;

  /// A refusal of the words, under the field.
  String? _textError;

  /// A refusal of the files, under them.
  String? _filesError;

  /// Any other failure, above the button, where what was typed stays.
  String? _refusal;

  final _textKey = GlobalKey();
  final _filesKey = GlobalKey();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  String get _path => disagreementPath(widget.id, placeId: widget.placeId);

  void _leave() => widget.placeId == null
      ? leaveReport(context, widget.id)
      : context.canPop()
      ? context.pop()
      : context.go(Routes.studentClass(widget.id));

  void _leaveSent() => leaveSaved(
    context,
    widget.placeId == null
        ? Routes.studentLesson(widget.id)
        : Routes.studentClass(widget.id),
  );

  /// Back to the lesson or class, read again, with [message] said when there
  /// is one.
  void _showReported(String? message) {
    if (widget.placeId == null) {
      return showReportedLesson(context, ref, widget.id, message);
    }
    ref.invalidate(groupClassProvider);
    if (message != null) sayNotice(ScaffoldMessenger.of(context), message);
    _leave();
  }

  /// The words, with the files that arrived.
  Future<void> _write() => _send(
    body: {
      'text': _text.text.trim(),
      if (_files.isNotEmpty) 'file_ids': [for (final f in _files) f.id],
    },
  );

  /// More files for the words already sent.
  Future<void> _addFiles() => _send(
    put: true,
    body: {
      'file_ids': [for (final f in _files) f.id],
    },
  );

  /// [changeLesson] for a class, whose notice is said over its page. True with
  /// this screen still open.
  Future<bool> _changeClass(Map<String, dynamic> body, {required bool put}) {
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context);
    final provider = groupClassProvider((id: widget.id, week: null));
    final groupClass = ref.read(provider.notifier);
    final path = put ? '$_path/files' : _path;
    return keepUntilDone(context, provider, () async {
      try {
        final answer = await groupClass.disagree(path, body, put: put);
        if (answer.notice case final notice?) sayNotice(messenger, notice);
        return stillOpen(this);
      } finally {
        // The page under this one may have been opened by the class's link.
        container.invalidate(groupClassProvider);
      }
    });
  }

  Future<void> _send({
    required Map<String, dynamic> body,
    bool put = false,
  }) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _textError = null;
      _filesError = null;
      _refusal = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      final open = widget.placeId == null
          ? await changeLesson(
              this,
              studentLessonProvider(widget.id),
              Routes.studentLesson(widget.id),
              (lesson) => lesson.change(
                put ? 'disagreement/files' : 'disagreement',
                body: body,
                put: put,
              ),
            )
          : await _changeClass(body, put: put);
      if (open && mounted) _leaveSent();
    } on Object catch (e) {
      if (!mounted || (e is ApiError && e.status == 401)) return;
      if (e is ApiError && e.status == 404) {
        return leaveGoneLesson(context, e.message);
      }
      final code = e is ApiError ? e.code : '';
      final message = refusalMessage(e);
      // Nothing more can be sent, also a second send after one whose answer
      // was lost: the lesson shows how it stands.
      if (code == _cantSend || code == 'cant_add_files') {
        return _showReported(message);
      }
      // Files that are on what was sent did arrive, so "The upload didn't
      // arrive" isn't said: the lesson shows them.
      final sentAlready = await _sentAlready(e, put, body);
      if (sentAlready) {
        if (!mounted || !stillOpen(this)) return;
        return _showReported(null);
      }
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() {
        _sending = false;
        if (code == 'disagree_text') {
          _textError = message;
        } else if (_aboutFiles.contains(code)) {
          _filesError = message;
        } else {
          _refusal = message;
        }
      });
      if (code == 'disagree_text') _show(_textKey);
      if (_aboutFiles.contains(code)) _show(_filesKey);
    }
  }

  /// Adding files again after an answer was lost: an API from before 24 Dec
  /// 2026 says `media_missing` for files it already has, as for one that never
  /// arrived, so the screen is read again to see whether they are there.
  Future<bool> _sentAlready(
    Object e,
    bool put,
    Map<String, dynamic> body,
  ) async {
    if (!put || e is! ApiError || e.code != 'media_missing') return false;
    try {
      final screen = await ref.refresh(
        disagreementScreenProvider(_path).future,
      );
      final sent = {
        for (final m in screen.disagreement?.messages ?? const [])
          for (final f in m.files) f.id,
      };
      return (body['file_ids'] as List).every(sent.contains);
    } on Object {
      return false;
    }
  }

  /// Brings a refusal beside the field or the files into view, at once with
  /// reduced motion.
  void _show(GlobalKey key) {
    final still = MediaQuery.disableAnimationsOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = key.currentContext;
      if (target == null || !target.mounted) return;
      Scrollable.ensureVisible(
        target,
        alignment: 0.3,
        duration: still ? Duration.zero : const Duration(milliseconds: 250),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = disagreementScreenProvider(_path);
    listenToReport(
      ref,
      context,
      provider,
      widget.placeId == null ? widget.id : null,
      closedCode: _cantSend,
    );
    return StudentReportPage<DisagreementScreen>(
      state: ref.watch(provider),
      closedCode: _cantSend,
      sending: _sending,
      refusal: _refusal,
      backLabel: widget.placeId == null ? backToLesson : backToClass,
      onBack: _leave,
      onRetry: () => ref.invalidate(provider),
      onSend: (screen) {
        if (_sending || _uploading) return null;
        if (screen.disagree != null) return _write;
        if (screen.disagreement?.addFiles != null && _files.isNotEmpty) {
          return _addFiles;
        }
        return null;
      },
      below: _below,
    );
  }

  List<Widget> _below(DisagreementScreen screen) {
    final form = screen.disagree;
    final written = screen.disagreement;
    final files = form != null ? form.files : written?.addFiles;
    return [
      if (written != null)
        DisagreementBox(
          filesPath: '$_path/files',
          disagreement: written,
          // The coach wrote first and waits for the family's side.
          asked: form != null,
          // The band already says "Disagreement" when there is no form.
          titled: form != null,
        ),
      if (form != null) ...[
        for (final line in form.lines)
          Text(
            SgFormat.wholeTimes(line),
            style: HiCoachText.bodyText.copyWith(color: context.colors.ink),
          ),
        KeyedSubtree(
          key: _textKey,
          child: HcTextField(
            label: form.field,
            controller: _text,
            maxLength: form.maxLength,
            maxLines: 6,
            enabled: !_sending,
            errorText: _textError,
            textCapitalization: TextCapitalization.sentences,
          ),
        ),
      ],
      if (files != null)
        AddFilesField(
          form: files,
          title: files.label,
          uploadPath: screen.filesPath,
          enabled: !_sending,
          onChanged: (arrived, {required uploading}) => setState(() {
            _files = arrived;
            _uploading = uploading;
            _filesError = null;
          }),
        ),
      if (_filesError case final error?)
        KeyedSubtree(key: _filesKey, child: StudentRefusal(error)),
    ];
  }
}

/// The code the screen and sending are refused with once nothing can be
/// written: the 48 hours are over, it was sent already, or HiCoach decided.
const _cantSend = 'cant_disagree';
