module Student
  # The page that reports weather on a group class for one of the family's places in it,
  # hicoach.app/home/classes/<place id>/weather: a lesson's page (WeatherPage), about the whole class.
  class ClassWeatherPage < WeatherPage
    def self.done_notice(place, phone: true) = super(place.group_class, phone: phone)

    def self.check_open!(place, now:)
      return if Weather::StudentReport.open?(place, now: now)

      raise Requests::Refused.new("not_reportable", Copy.refusal("student_class_not_reportable"))
    end

    def initialize(place, now:)
      super(place.group_class, now: now)
      @place = place
    end

    def lesson_path = ClassNoShowPage.class_path(@place)
    def path = "/home/classes/#{@place.id}/weather"
    def keep_label = "Back to the class"

    private

    # Asked before the class, the coach's silence is no yes (Weather::AskTheCoach).
    def silence = before_start? ? "HiCoach asks, and nobody is charged until #{coach_first_name} answers" : super

    # A class gives no credit: what is played is what is paid for.
    def note_for(stop)
      played = stop[:played_minutes]
      "#{played.zero? ? 'Nothing' : Copy.duration(played)} counts as played" if stop[:unplayed_minutes].positive?
    end

    def what_happens
      note = " A paid month isn't refunded for weather." if @place.monthly
      return "If #{coach_first_name} agrees before the class starts, it is cancelled for everyone and nobody is charged for it.#{note}" if before_start?
      return "#{coach_first_name} counts the whole class as played when weather stops it, so the price stays the same." if whole_lesson?

      "If #{coach_first_name} agrees, it counts for everyone in the class: each student pays only for the time played.#{note}"
    end
  end
end
