module Student
  # The page that reports that the coach didn't show up for one student's place in a group class,
  # hicoach.app/home/classes/<place id>/no-show: a lesson's page (NoShowPage).
  class ClassNoShowPage < NoShowPage
    TAKEN_BACK_NOTICE = "The report is taken back. The place stays as booked.".freeze

    def self.done_notice(place, phone: true) = super(place.group_class, phone: phone)

    def self.check_open!(place, now:)
      raise Requests::Refused.new("not_reportable", NoShows.not_reportable(place)) unless NoShows::Report.open?(place, now: now)
    end

    # The class's own page, for the week the place is in.
    def self.class_path(place) = Home.class_path(place.group_class)

    def initialize(place, user)
      super(place.group_class)
      @place = place
      @user = user
      @words = GroupClasses::NoShowWords.new(NoShowReport.new(group_class_place: place))
    end

    def back_path = self.class.class_path(@place)
    def path = "/home/classes/#{@place.id}/no-show"
    def line = "#{App::Words.group_class(@place.group_class)}, #{Copy.day_time(@place.group_class.starts_at)}"

    def intro_lines
      went_ahead = @words.if_went_ahead(@user)
      [ "#{coach_first_name} is asked whether this is right, and can answer until #{answer_by_words}. If #{coach_first_name} " \
        "agrees or doesn't answer, #{@words.nothing_charged(@user)}#{', and nobody else in the class pays either' if @place.group_class.joined > 1}.",
        ("If #{coach_first_name} says the class went ahead, #{went_ahead}." if went_ahead), also_line,
        "If #{coach_first_name} turns out to be late, you can take this back." ].compact
    end

    def keep_label = "Back to the class"

    private

    # "This report counts for Noah's place too."
    def also_line
      others = NoShows::Report.also_for(@place, @user).map { _1.learner.user_id == @user.id ? "your own" : "#{Copy.first_name(_1.learner.name)}'s" }
      "This report counts for #{others.to_sentence} place#{"s" if others.many?} too." if others.any?
    end

    def answer_by_words = NoShowReport.new(group_class_place: @place).answer_by_words
  end
end
