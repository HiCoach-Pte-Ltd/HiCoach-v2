import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/avatar.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump.dart';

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
}
