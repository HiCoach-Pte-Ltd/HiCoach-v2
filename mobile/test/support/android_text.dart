import 'package:material_ui/material_ui.dart';

/// Android 14 and later's own text at its largest, 200%: small words double,
/// big ones grow less, and what is 100 or more stays as it is. The sizes are
/// Android's (developer.android.com, "Non-linear font scaling"; the steps are
/// FontScaleConverterFactory's).
class AndroidText extends TextScaler {
  const AndroidText();

  static const _from = [8, 10, 12, 14, 18, 20, 24, 30, 100];
  static const _to = [16, 20, 24, 26, 30, 34, 36, 38, 100];

  @override
  double scale(double size) {
    if (size <= _from.first) return size * 2;
    for (var i = 1; i < _from.length; i++) {
      if (size > _from[i]) continue;
      final part = (size - _from[i - 1]) / (_from[i] - _from[i - 1]);
      return _to[i - 1] + (_to[i] - _to[i - 1]) * part;
    }
    return size;
  }

  @override
  double get textScaleFactor => 2;
}

/// [child] as Android 14 and later draws it with text at 200%.
Widget androidText(Widget child) => Builder(
  builder: (context) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: const AndroidText()),
    child: child,
  ),
);
