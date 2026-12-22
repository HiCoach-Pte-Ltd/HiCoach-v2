import '../../core/models/json_fields.dart';
import 'booking_models.dart';
import 'review_models.dart';

// What GET /api/v1/student/explore answers (docs/api/README.md, "Find a
// coach"; slice 11, pieces 8 and 9). Who is listed, the order, the distances and
// every word are the backend's and are shown as they are.

/// What Find a coach is asked for: the sport, the tags ticked and the area.
/// Null and empty mean none; the server leaves out what isn't on its lists.
class FindCoachQuery {
  const FindCoachQuery({this.sport, this.tags = const [], this.area});

  /// The filters in a link's or route's address: `?sport=tennis&tags=
  /// kid_friendly&tags=balls_provided&area=tampines`, as hicoach.app/explore
  /// writes them.
  factory FindCoachQuery.fromUri(Uri uri) {
    String? one(String key) => switch (uri.queryParameters[key]) {
      final v? when v.isNotEmpty => v,
      _ => null,
    };
    return FindCoachQuery(
      sport: one('sport'),
      tags: [
        for (final tag in uri.queryParametersAll['tags'] ?? const <String>[])
          if (tag.isNotEmpty) tag,
      ],
      area: one('area'),
    );
  }

  final String? sport;
  final List<String> tags;
  final String? area;

  bool get isEmpty => sport == null && tags.isEmpty && area == null;

  FindCoachQuery withSport(String? sport) =>
      // The tags belong to a sport: a new sport starts with none ticked.
      FindCoachQuery(
        sport: sport,
        tags: sport == this.sport ? tags : const [],
        area: area,
      );

  FindCoachQuery withTag(String tag, bool on) => FindCoachQuery(
    sport: sport,
    tags: [
      for (final t in tags)
        if (t != tag) t,
      if (on) tag,
    ],
    area: area,
  );

  FindCoachQuery withoutTags() => FindCoachQuery(sport: sport, area: area);

  FindCoachQuery withArea(String? area) =>
      FindCoachQuery(sport: sport, tags: tags, area: area);

  /// The query to send with [page], each tag as `tags[]`, as Rails reads a
  /// list (the booking screen sends `times[]` the same way).
  Map<String, Object> toQuery(int page) => {
    'sport': ?sport,
    if (tags.isNotEmpty) 'tags[]': tags,
    'area': ?area,
    if (page > 1) 'page': '$page',
  };

  @override
  bool operator ==(Object other) =>
      other is FindCoachQuery &&
      other.sport == sport &&
      other.area == area &&
      other.tags.length == tags.length &&
      other.tags.every(tags.contains);

  @override
  int get hashCode => Object.hash(sport, area, Object.hashAllUnordered(tags));
}

/// A sport or an area to pick: its key to send (null for "Any sport" and
/// "Anywhere in Singapore") and its name.
typedef FindCoachChoice = ({String? key, String name});

FindCoachChoice _choice(Map<String, dynamic> j) =>
    (key: jsonOptString(j, 'key'), name: jsonString(j, 'name'));

/// A tag once a sport is picked, and whether it is ticked.
typedef FindCoachTag = ({String key, String label, bool picked});

/// The banner at the top of Find a coach: its image, the words a screen
/// reader says for it, and the hicoach.app page it opens.
typedef FindCoachBanner = ({String imageUrl, String altText, String? linkUrl});

/// One page of Find a coach, with the words of the whole screen.
class FindCoachPage {
  FindCoachPage.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      line = jsonString(j, 'line'),
      banner = switch (j['banner']) {
        final Map<String, dynamic> b => (
          imageUrl: jsonString(b, 'image_url'),
          altText: jsonString(b, 'alt_text'),
          linkUrl: jsonOptString(b, 'link_url'),
        ),
        _ => null,
      },
      sportLabel = jsonString(j, 'sport_label'),
      sport = jsonOptString(j, 'sport'),
      sports = jsonList(j, 'sports', _choice),
      tagsLabel = jsonString(j, 'tags_label'),
      tagsHint = jsonString(j, 'tags_hint'),
      tags = jsonList(
        j,
        'tags',
        (t) => (
          key: jsonString(t, 'key'),
          label: jsonString(t, 'label'),
          picked: jsonBool(t, 'picked'),
        ),
      ),
      areaLabel = jsonString(j, 'area_label'),
      areaHint = jsonString(j, 'area_hint'),
      area = jsonOptString(j, 'area'),
      areas = jsonList(j, 'areas', _choice),
      favouritesHeading = jsonString(j, 'favourites_heading'),
      favourites = jsonList(j, 'favourites', CoachCard.fromJson),
      coachesHeading = jsonString(j, 'coaches_heading'),
      coaches = jsonList(j, 'coaches', CoachCard.fromJson),
      nextPage = jsonOptInt(j, 'next_page'),
      moreLabel = jsonString(j, 'more_label'),
      empty = switch (jsonOptMap(j, 'empty')) {
        final e? => (
          line: jsonString(e, 'line'),
          clearTagsLabel: jsonOptString(e, 'clear_tags_label'),
        ),
        null => null,
      },
      // A server from before piece 9 sends none of these: no switch shows.
      classesHeading = j.containsKey('classes_heading')
          ? jsonString(j, 'classes_heading')
          : null,
      classes = j.containsKey('classes')
          ? jsonList(j, 'classes', ClassRow.fromJson)
          : const [],
      classesEmpty = j.containsKey('classes_empty')
          ? jsonString(j, 'classes_empty')
          : null;

  FindCoachPage._more(FindCoachPage first, FindCoachPage next)
    : title = first.title,
      line = first.line,
      banner = first.banner,
      sportLabel = first.sportLabel,
      sport = first.sport,
      sports = first.sports,
      tagsLabel = first.tagsLabel,
      tagsHint = first.tagsHint,
      tags = first.tags,
      areaLabel = first.areaLabel,
      areaHint = first.areaHint,
      area = first.area,
      areas = first.areas,
      favouritesHeading = first.favouritesHeading,
      favourites = first.favourites,
      coachesHeading = first.coachesHeading,
      coaches = [...first.coaches, ...next.coaches],
      nextPage = next.nextPage,
      moreLabel = first.moreLabel,
      empty = first.empty,
      classesHeading = first.classesHeading,
      classes = first.classes,
      classesEmpty = first.classesEmpty;

  /// The cards of [next] under these, and its next page.
  FindCoachPage followedBy(FindCoachPage next) =>
      FindCoachPage._more(this, next);

  final String title;
  final String line;

  /// The banner HiCoach staff put up, at the top of the screen; null while
  /// none is live, and from a server older than slice 11's piece 10. Opens
  /// [FindCoachBanner.linkUrl] on hicoach.app, or nothing without one.
  final FindCoachBanner? banner;
  final String sportLabel;

  /// The sport in use; null for any.
  final String? sport;

  /// "Any sport" first, then the sports with a coach to find.
  final List<FindCoachChoice> sports;
  final String tagsLabel;
  final String tagsHint;

  /// Empty until a sport is picked.
  final List<FindCoachTag> tags;
  final String areaLabel;
  final String areaHint;

  /// The area in use; null for anywhere.
  final String? area;

  /// "Anywhere in Singapore" first, then the areas A to Z.
  final List<FindCoachChoice> areas;
  final String favouritesHeading;

  /// The login's own, on the first page only; empty with none.
  final List<CoachCard> favourites;
  final String coachesHeading;
  final List<CoachCard> coaches;

  /// The page "Show more coaches" asks for; null on the last.
  final int? nextPage;
  final String moreLabel;

  /// What shows in place of the cards when there are none: the line, and
  /// "Clear the tags" while tags are ticked.
  final ({String line, String? clearTagsLabel})? empty;

  /// "Group classes", the switch's second half; null from a server without
  /// them.
  final String? classesHeading;

  /// The classes anyone can join for the sport picked, from the first page.
  final List<ClassRow> classes;

  /// What shows when [classes] is empty.
  final String? classesEmpty;
}

/// A group class in Find a coach, as on the coach's booking page, with its
/// coach and the distance from the area. It opens the class, whose
/// hicoach.app address is [webUrl].
class ClassRow {
  ClassRow.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      whenLine = jsonString(j, 'when_line'),
      coachLine = j.containsKey('coach_line')
          ? jsonString(j, 'coach_line')
          : null,
      locationName = jsonString(j, 'location_name'),
      distanceLine = j.containsKey('distance_line')
          ? jsonOptString(j, 'distance_line')
          : null,
      placesLine = jsonString(j, 'places_line'),
      priceLine = jsonString(j, 'price_line'),
      firstLine = jsonOptString(j, 'first_line'),
      webUrl = jsonString(j, 'web_url');

  final String title;

  /// "Wed 16 Dec, 8:00 am · 1 h".
  final String whenLine;

  /// "With Daniel Reyes"; null on the coach's own booking screen.
  final String? coachLine;
  final String locationName;

  /// "About 4 km from Tampines"; null without an area or a position.
  final String? distanceLine;

  /// "2 of 4 places left", "Full", "Your place is booked".
  final String placesLine;
  final String priceLine;

  /// "What you need first: …", or null.
  final String? firstLine;
  final String webUrl;
}

/// A coach on Find a coach, as hicoach.app's card has them.
class CoachCard {
  CoachCard.fromJson(Map<String, dynamic> j)
    : slug = jsonString(j, 'slug'),
      name = jsonString(j, 'name'),
      photoUrl = jsonOptString(j, 'photo_url'),
      badge = switch (jsonOptMap(j, 'badge')) {
        final b? => (
          label: jsonString(b, 'label'),
          spoken: jsonString(b, 'spoken'),
          seal: badgeSeal(b),
        ),
        null => null,
      },
      rating = CoachRating.fromJson(jsonMap(j, 'rating')),
      sportLines = jsonStrings(j, 'sport_lines'),
      distanceLine = jsonOptString(j, 'distance_line'),
      tags = jsonStrings(j, 'tags'),
      heart = switch ((j['favourite'], jsonOptString(j, 'heart_label'))) {
        (final bool on, final String label) => (on: on, label: label),
        _ => null,
      };

  /// Opens the booking screen.
  final String slug;
  final String name;
  final String? photoUrl;

  /// "Verified Coach" with the filled seal, or "ID checked" with its outline,
  /// and the words for a screen reader; null unless HiCoach has checked them.
  final ({String label, String spoken, bool seal})? badge;
  final CoachRating rating;

  /// "Tennis, S$80 an hour".
  final List<String> sportLines;

  /// "About 4 km from Tampines"; null without an area.
  final String? distanceLine;
  final List<String> tags;

  /// Whether the coach is a favourite and the heart's name for a screen
  /// reader; null on the login's own card, which has no heart.
  final ({bool on, String label})? heart;
}
