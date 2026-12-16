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
    NO_MATCH = "No coaches match. Try fewer tags or another area.".freeze
    CLEAR_TAGS = "Clear the tags".freeze
    NONE_YET = "No coaches are in Find a coach yet. If you have a coach, open the link to their booking page.".freeze
    CLASSES = "Group classes".freeze
    CLASSES_LINE = "Classes any student can join. Open one to see its page and join.".freeze
    NO_CLASSES = "No group classes are open to join yet.".freeze
    NO_SPORT_CLASSES = "No %s group classes are open to join yet.".freeze

    # What shows in place of the classes when there are none.
    def self.no_classes(sport) = sport ? format(NO_SPORT_CLASSES, sport.name.downcase) : NO_CLASSES

    # "With Daniel Reyes": the coach under a class.
    def self.with_coach(name) = "With #{name}"
  end
end
