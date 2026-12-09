import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../models/lesson_card.dart';

/// The icon beside a card's rain forecast: it follows the kind of sky the
/// forecast describes (Joshua, 9 Dec 2026), a cloud for "Cloudy" and a moon
/// for a fair night. A forecast with only a chance of rain, or words the
/// server doesn't know, keeps the raindrop.
IconData rainIcon(LessonRain rain) => switch (rain.sky) {
  'thunder' => Symbols.thunderstorm_rounded,
  'rain' => Symbols.rainy_rounded,
  'haze' => Symbols.foggy_rounded,
  'wind' => Symbols.air_rounded,
  'cloudy' => Symbols.cloud_rounded,
  'partly_cloudy_day' => Symbols.partly_cloudy_day_rounded,
  'partly_cloudy_night' => Symbols.partly_cloudy_night_rounded,
  'sunny' => Symbols.sunny_rounded,
  'clear_night' => Symbols.clear_night_rounded,
  _ => Symbols.water_drop_rounded,
};
