module Explore
  # Find a coach's words, the same on hicoach.app/explore (web/explore/show.html.erb) and in the app's screen
  # (Student::App::FindCoach), so the two never say it differently.
  module Words
    TITLE = "Find a coach".freeze
    LINE = "Pick a sport and your area. Open a coach to see their free times and book a lesson.".freeze
    SPORT = "Sport".freeze
    ANY_SPORT = "Any sport".freeze
    TAGS = "Tags".freeze
    TAGS_HINT = "Coaches with every tag you tick.".freeze
    AREA = "Your area".freeze
    ANYWHERE = "Anywhere in Singapore".freeze
    AREA_HINT = "The coaches nearest your area come first.".freeze
    COACHES = "Coaches".freeze
    MORE = "Show more coaches".freeze
    NO_MATCH = "No coaches match. Try fewer tags.".freeze
    CLEAR_TAGS = "Clear the tags".freeze
    CLASSES = "Group classes".freeze
    SEE_CLASSES = "See group classes".freeze
    NO_CLASSES = "No group classes to join yet.".freeze
    NONE_YET = "No coaches are in Find a coach yet. If you have a coach, open the link to their booking page.".freeze
  end
end
