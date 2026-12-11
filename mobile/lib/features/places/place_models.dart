import '../../core/models/json_fields.dart';

/// One of Google's suggestions for what was typed. It becomes a saved place
/// only once it is picked (`POST /api/v1/places`).
class PlaceSuggestion {
  const PlaceSuggestion({
    required this.googlePlaceId,
    required this.name,
    required this.address,
    this.ticket,
  });

  final String googlePlaceId;
  final String name;
  final String? address;

  /// What a student's booking sends back for the one picked (an hour long).
  final String? ticket;

  factory PlaceSuggestion.fromJson(Map<String, dynamic> j) => PlaceSuggestion(
    googlePlaceId: jsonString(j, 'google_place_id'),
    name: jsonString(j, 'name'),
    address: jsonOptString(j, 'address'),
    ticket: jsonOptString(j, 'ticket'),
  );
}

/// A place the coach used before. It is already saved, so picking it asks
/// nothing more of the server.
class RecentPlace {
  const RecentPlace({
    required this.placeId,
    required this.name,
    required this.address,
  });

  final String placeId;
  final String name;
  final String? address;

  factory RecentPlace.fromJson(Map<String, dynamic> j) => RecentPlace(
    placeId: jsonString(j, 'place_id'),
    name: jsonString(j, 'name'),
    address: jsonOptString(j, 'address'),
  );
}

/// The answer to `GET /api/v1/places`.
class PlaceSearch {
  const PlaceSearch({
    required this.suggestions,
    required this.recent,
    required this.credit,
    required this.minLetters,
  });

  final List<PlaceSuggestion> suggestions;
  final List<RecentPlace> recent;

  /// The words Google asks to see under its suggestions ("Google Maps").
  final String credit;

  /// Under this many letters the server asks Google nothing.
  final int minLetters;

  factory PlaceSearch.fromJson(Map<String, dynamic> j) => PlaceSearch(
    suggestions: jsonList(j, 'suggestions', PlaceSuggestion.fromJson),
    recent: jsonList(j, 'recent', RecentPlace.fromJson),
    credit: jsonString(j, 'credit'),
    minLetters: jsonInt(j, 'min_letters'),
  );
}

/// What a lesson's or class's screen shows about its place beyond the words:
/// the saved place (null for a place that was only typed), the "Court or
/// meeting point" line, and the address that opens Google Maps there.
class LessonPlace {
  const LessonPlace({this.id, this.detail, this.mapsUrl});

  final String? id;
  final String? detail;
  final String? mapsUrl;

  /// A server from before places were picked sends no `place` at all.
  factory LessonPlace.fromJson(Map<String, dynamic>? j) => j == null
      ? const LessonPlace()
      : LessonPlace(
          id: jsonOptString(j, 'id'),
          detail: jsonOptString(j, 'detail'),
          mapsUrl: jsonOptString(j, 'maps_url'),
        );
}
