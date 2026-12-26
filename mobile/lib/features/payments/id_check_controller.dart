import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/media/bucket_upload.dart';
import '../../core/models/json_fields.dart';
import '../settings/settings_controller.dart';
import '../setup/setup_controller.dart' show setupChanged;
import 'wallet_controller.dart';

const _path = '/api/v1/coach/id_check';

/// "Your ID" (`GET /api/v1/coach/id_check`), in the API's words.
class IdCheckPage {
  const IdCheckPage({
    required this.title,
    required this.lines,
    required this.askedAgainLine,
    required this.sides,
    required this.button,
  });

  final String title;
  final List<String> lines;

  /// Why HiCoach asks for new pictures; null when it doesn't.
  final String? askedAgainLine;

  /// The sides to send; none while HiCoach looks at them, or has.
  final List<({String side, String label})> sides;
  final String? button;

  factory IdCheckPage.fromJson(Map<String, dynamic> json) => IdCheckPage(
    title: jsonString(json, 'title'),
    lines: jsonStrings(json, 'lines'),
    askedAgainLine: jsonOptString(json, 'asked_again_line'),
    sides: jsonList(
      json,
      'sides',
      (s) => (side: jsonString(s, 'side'), label: jsonString(s, 'label')),
    ),
    button: jsonOptString(json, 'button'),
  );
}

final idCheckProvider =
    AsyncNotifierProvider.autoDispose<IdCheckController, IdCheckPage>(
      IdCheckController.new,
    );

class IdCheckController extends AsyncNotifier<IdCheckPage> {
  @override
  Future<IdCheckPage> build() async =>
      IdCheckPage.fromJson(await ref.watch(apiClientProvider).get(_path));

  /// Sends one JPEG for each side straight to the bucket, then both to
  /// HiCoach's staff. Throws ApiError, or [UploadFailed].
  Future<void> send(Map<String, Uint8List> jpegs) async {
    final api = ref.read(apiClientProvider);
    final still = api.samePerson();
    final dio = ref.read(dioProvider);
    final isWeb = ref.read(isWebProvider);
    final ids = <String>[];
    for (final MapEntry(key: side, value: jpeg) in jpegs.entries) {
      still();
      final ticket = await api.post(
        '$_path/files',
        body: {
          'side': side,
          'content_type': 'image/jpeg',
          'byte_size': jpeg.length,
        },
      );
      await sendToBucket(
        dio,
        ticket,
        isWeb: isWeb,
        byteSize: jpeg.length,
        open: () => Stream.value(jpeg),
      );
      ids.add(jsonString(ticket, 'id'));
    }
    still();
    final page = IdCheckPage.fromJson(
      await api.put(_path, body: {'file_ids': ids}),
    );
    if (!ref.mounted) return;
    state = AsyncData(page);
    // Each asks for the picture, or says that the payout waits for it.
    ref
      ..invalidate(walletProvider)
      ..invalidate(settingsProvider);
    setupChanged(ref);
  }
}
