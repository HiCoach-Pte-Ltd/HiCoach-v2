import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/page_band.dart';

/// The page has the one kind of top (docs/brand.md) with [title] in it.
void expectPageBand(String title) => expect(
  find.descendant(of: find.byType(HcPageBand), matching: find.text(title)),
  findsOneWidget,
);
