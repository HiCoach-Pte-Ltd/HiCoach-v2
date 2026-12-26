import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/media/bucket_upload.dart';

/// A bucket that takes one piece of 64 KB every [every], and after [stopAt]
/// pieces nothing more.
class _SlowBucket implements HttpClientAdapter {
  _SlowBucket({required this.every, this.stopAt});

  final Duration every;
  final int? stopAt;
  final got = <int>[];
  late RequestOptions asked;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    asked = options;
    var pieces = 0;
    await for (final piece in requestStream!) {
      got.addAll(piece);
      if (++pieces == stopAt) await Completer<void>().future;
      await Future<void>.delayed(every);
    }
    return ResponseBody.fromString('', 200);
  }

  @override
  void close({bool force = false}) {}
}

const _ticket = <String, dynamic>{
  'upload_url': 'https://bucket.example/one',
  'headers': <String, dynamic>{},
};

void main() {
  final photo = Uint8List.fromList(List.generate(300 * 1024, (i) => i % 251));

  // Pumped, so that the minutes pass at once.
  (List<double>, Future<Object?>) send(_SlowBucket bucket) {
    final seen = <double>[];
    final sent = sendToBucket(
      Dio()..httpClientAdapter = bucket,
      _ticket,
      isWeb: false,
      byteSize: photo.length,
      open: () => Stream.value(photo),
      onProgress: seen.add,
    );
    return (seen, sent.then<Object?>((_) => null, onError: (Object e) => e));
  }

  testWidgets('a slow upload that keeps moving gets there, and says how far', (
    t,
  ) async {
    final bucket = _SlowBucket(every: const Duration(seconds: 100));
    final (seen, sent) = send(bucket);
    await t.pump();
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(seconds: 100));
    }
    expect(await sent, isNull);
    expect(bucket.got, photo);
    expect(seen.length, 5);
    expect(seen.last, 1);
    // A browser stops the whole request after these two together.
    expect(bucket.asked.receiveTimeout, const Duration(minutes: 15));
  });

  testWidgets('a signal that goes silent is given up after 2 minutes', (
    t,
  ) async {
    final (seen, sent) = send(
      _SlowBucket(every: const Duration(seconds: 1), stopAt: 4),
    );
    Object? failed;
    unawaited(sent.then((e) => failed = e));
    await t.pump();
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    await t.pump(const Duration(seconds: 115));
    expect(failed, isNull);
    await t.pump(const Duration(seconds: 6));
    expect('$failed', "The upload didn't finish. Try again.");
    expect(seen.last, lessThan(1));
  });
}
