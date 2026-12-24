import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/media/bucket_upload.dart';
import '../../core/media/lost_pick.dart';
import '../../core/media/media_picker.dart';
import '../../core/models/json_fields.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/side_by_side.dart';
import '../../core/widgets/whole_text.dart';
import 'lesson_details.dart';

/// Where the coach's files for a lesson's disagreement go
/// (docs/api/README.md, "Photos and PDFs on a disagreement").
String disagreementFilesPath(String lessonId) =>
    '/api/v1/coach/lessons/$lessonId/disagreement/files';

/// A file that has arrived and waits to be sent with the form.
typedef ArrivedFile = ({String id, String name});

/// The photos and PDFs going with a form: each is uploaded as soon as it is
/// picked, and listed with "Remove" until the form is sent. [onChanged] gives
/// the form those that arrived, and whether one is still on its way.
class AddFilesField extends ConsumerStatefulWidget {
  const AddFilesField({
    super.key,
    required this.lessonId,
    required this.form,
    required this.title,
    required this.enabled,
    required this.onChanged,
    this.uploadPath,
  });

  final String lessonId;
  final AddFilesForm form;
  final String title;

  /// Where upload links are asked for; null for the coach's endpoint. The
  /// student's API names its own (`files_api_path`).
  final String? uploadPath;

  /// Off while the form itself is being sent.
  final bool enabled;
  final void Function(List<ArrivedFile> files, {required bool uploading})
  onChanged;

  @override
  ConsumerState<AddFilesField> createState() => _AddFilesFieldState();
}

class _AddFilesFieldState extends ConsumerState<AddFilesField>
    with OffersLostPick {
  /// The lesson is in it.
  @override
  String get pickPage =>
      widget.uploadPath ?? disagreementFilesPath(widget.lessonId);

  final _files = <ArrivedFile>[];

  /// The name of the file on its way.
  String? _uploading;
  String? _error;

  /// Says the new state to the form as well.
  void _set(VoidCallback change) {
    if (!mounted) return;
    setState(change);
    widget.onChanged(List.of(_files), uploading: _uploading != null);
  }

  Future<void> _addPhoto() async {
    final photo = await pickOrSay(
      () => pickHere(ref.read(mediaPickerProvider).pickEvidencePhoto),
      failed: () => _set(
        () => _error =
            "Couldn't open that photo. Try again, or pick another one.",
      ),
    );
    if (photo != null && mounted) await _usePhoto(photo);
  }

  Future<void> _usePhoto(PickedPhoto photo) async {
    leaveLostPick();
    // Photos have no name worth showing: "Photo 1", "Photo 2".
    var number = 1;
    while (_files.any((f) => f.name == 'Photo $number')) {
      number++;
    }
    await _upload(
      'Photo $number',
      'image/jpeg',
      () => compute(plainPhoto, photo.bytes),
      unreadable: "This photo can't be read. Pick a JPG or PNG.",
    );
  }

  Future<void> _addPdf() async {
    final pdf = await pickOrSay(
      ref.read(mediaPickerProvider).pickPdf,
      failed: () => _set(
        () =>
            _error = "Couldn't open that PDF. Try again, or pick another one.",
      ),
    );
    if (pdf == null) return;
    if (pdf.byteSize > widget.form.maxBytes) {
      final megabytes = widget.form.maxBytes ~/ (1024 * 1024);
      _set(() => _error = 'A file can be up to $megabytes MB.');
      return;
    }
    // The server looks at the start of the file too, but only once everything
    // is sent, when it can't say which file it was.
    await _upload(pdf.name, 'application/pdf', () async {
      final bytes = await pdf.read();
      return String.fromCharCodes(bytes.take(5)) == '%PDF-' ? bytes : null;
    }, unreadable: "${pdf.name} isn't a PDF. Pick a PDF.");
  }

  /// [unreadable] is said when [read] gives nothing: not the kind it should be.
  Future<void> _upload(
    String name,
    String contentType,
    Future<Uint8List?> Function() read, {
    required String unreadable,
  }) async {
    _set(() {
      _uploading = name;
      _error = null;
    });
    final api = ref.read(apiClientProvider);
    final dio = ref.read(dioProvider);
    final isWeb = ref.read(isWebProvider);
    String? error;
    try {
      final bytes = await read();
      if (bytes == null) {
        error = unreadable;
        return;
      }
      final ticket = await api.post(
        pickPage,
        body: {
          'name': name,
          'content_type': contentType,
          'byte_size': bytes.length,
        },
        // Only a link: with no answer, nothing was added.
        asks: true,
      );
      await sendToBucket(
        dio,
        ticket,
        isWeb: isWeb,
        byteSize: bytes.length,
        open: () => Stream.value(bytes),
      );
      _files.add((id: jsonString(ticket, 'id'), name: name));
    } on ApiError catch (e) {
      error = e.message;
    } on UploadFailed catch (e) {
      error = e.message;
    } on FormatException {
      error = unreadableAnswer;
    } finally {
      _set(() {
        _uploading = null;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final full = _files.length >= widget.form.left;
    final open = widget.enabled && _uploading == null && !full;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        Text(
          widget.title,
          style: HiCoachText.label.copyWith(
            color: c.ink,
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          widget.form.line,
          style: HiCoachText.caption.copyWith(color: c.grey),
        ),
        for (final file in _files)
          Row(
            children: [
              Expanded(
                child: Text(
                  file.name,
                  style: HiCoachText.label.copyWith(color: c.ink),
                ),
              ),
              TextButton(
                onPressed: widget.enabled
                    ? () => _set(() => _files.remove(file))
                    : null,
                child: Text('Remove', semanticsLabel: 'Remove ${file.name}'),
              ),
            ],
          ),
        if (_uploading case final name?)
          Semantics(
            liveRegion: true,
            child: Text(
              '$name, uploading',
              style: HiCoachText.label.copyWith(color: c.grey),
            ),
          ),
        if (_error case final error?)
          Semantics(
            liveRegion: true,
            child: Text(
              error,
              style: HiCoachText.label.copyWith(color: c.danger),
            ),
          ),
        if (lostPick case (photo: final photo?, video: _) && final pick
            when !full)
          LostPickOffer(
            pick: pick,
            onAdd: open ? () => _usePhoto(photo) : null,
            onLeave: leaveLostPick,
          ),
        if (!full)
          HcSideBySide(
            spacing: HiCoachShape.space8,
            children: [
              OutlinedButton(
                onPressed: open ? _addPhoto : null,
                child: const HcWholeWords(
                  'Add a photo',
                  textAlign: TextAlign.center,
                ),
              ),
              OutlinedButton(
                onPressed: open ? _addPdf : null,
                child: const HcWholeWords(
                  'Add a PDF',
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// A photo or PDF one side sent: tapping opens it, through a link asked for
/// then, since it only works for a few minutes.
class SentFileLink extends ConsumerStatefulWidget {
  const SentFileLink({
    super.key,
    required this.lessonId,
    required this.id,
    required this.label,
    this.apiPath,
  });

  final String lessonId;
  final String id;
  final String label;

  /// Where the link is asked for; null for the coach's endpoint. The
  /// student's API names it on each file.
  final String? apiPath;

  @override
  ConsumerState<SentFileLink> createState() => _SentFileLinkState();
}

class _SentFileLinkState extends ConsumerState<SentFileLink> {
  bool _opening = false;

  Future<void> _open() async {
    setState(() => _opening = true);
    final messenger = ScaffoldMessenger.of(context);
    final sharing = ref.read(sharingProvider);
    String? error;
    try {
      final json = await ref
          .read(apiClientProvider)
          .get(
            widget.apiPath ??
                '${disagreementFilesPath(widget.lessonId)}/${widget.id}',
          );
      if (!await sharing.open(Uri.parse(jsonString(json, 'url')))) {
        error = "That file couldn't be opened.";
      }
    } on ApiError catch (e) {
      error = e.message;
    } on FormatException {
      error = unreadableAnswer;
    }
    if (error != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error)));
    }
    if (mounted) setState(() => _opening = false);
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: _opening ? null : _open,
    style: TextButton.styleFrom(
      padding: EdgeInsets.zero,
      alignment: Alignment.centerLeft,
    ),
    icon: const Icon(Symbols.attach_file_rounded, size: 20),
    label: Text(widget.label),
  );
}
