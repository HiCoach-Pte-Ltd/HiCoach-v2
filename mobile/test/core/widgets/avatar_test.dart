import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/avatar.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../../support/pump.dart';

/// Answers every address with [_bytes], a photo as a coach uploads one.
class _Photos implements HttpClient, HttpClientRequest, HttpClientResponse {
  _Photos(this._bytes);

  final List<int> _bytes;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
  @override
  set autoUncompress(bool _) {}
  @override
  Future<HttpClientRequest> getUrl(Uri _) async => this;
  @override
  Future<HttpClientResponse> close({bool force = false}) async => this;
  @override
  int get statusCode => 200;
  @override
  int get contentLength => _bytes.length;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      Stream<List<int>>.value(_bytes)
          .listen(onData, onError: onError, onDone: onDone);
}

void main() {
  // Coach screens audit, finding 8. A browser draws a photo from another site
  // as a plain picture, which Flutter gives a focus node of its own: Tab
  // stopped on it and showed nothing. That node only exists in a browser, so
  // this stands one in its place.
  testWidgets('a photo takes no press of Tab', (t) async {
    await t.pumpWidget(
      wrap(const HcAvatar(name: 'James', photoUrl: 'https://photo.example/j')),
    );
    final picture = FocusNode();
    addTearDown(picture.dispose);
    picture.attach(t.element(find.byType(Image))).reparent();
    expect(picture.canRequestFocus, isFalse);
  });

  // A page of Find a coach has 20 coaches. At their full size the photos took
  // 93 MB of a phone's memory.
  testWidgets('photos are kept in memory at the size they are shown', (
    t,
  ) async {
    final photo = img.encodeJpg(img.Image(width: 1080, height: 1080));
    debugNetworkImageHttpClientProvider = () => _Photos(photo);
    imageCache.clear();
    await t.pumpWidget(
      wrap(
        Wrap(
          children: [
            for (var i = 0; i < 20; i++)
              HcAvatar(
                name: 'A',
                photoUrl: 'https://photo.example/$i',
                size: 56,
              ),
          ],
        ),
      ),
    );
    for (var i = 0; i < 40 && imageCache.pendingImageCount > 0; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await t.pump();
    }
    debugNetworkImageHttpClientProvider = null;
    expect(imageCache.currentSize, 20);
    // 56 points on a phone with 3 pixels to a point, 4 bytes each.
    expect(imageCache.currentSizeBytes, 20 * 168 * 168 * 4);
  });
}
