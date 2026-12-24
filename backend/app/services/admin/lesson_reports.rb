module Admin
  # What the two sides reported about a lesson, oldest first: weather, no-shows and a disagreement, with how each
  # was answered. For the lesson's page and a disputed payment's evidence (DisputeEvidence).
  # A group class place has only its student's report that the coach didn't show up, and a disagreement about it.
  class LessonReports
    Row = Data.define(:at, :what, :text)

    ANSWERS = { "waiting" => "the coach hasn't answered yet", "declined" => "the coach said no",
                "withdrawn" => "the student took it back", "closed" => "it was cancelled another way first" }.freeze

    # How a student's report (NoShowReport, StudentWeatherReport) was answered. One nobody answered in time is
    # accepted with no answered_by.
    def self.answer(report)
      return "nobody did during the class" unless report
      return ANSWERS.fetch(report.status) unless report.status.in?(%w[accepted overruled])
      return "nobody answered in time, so it stood" unless report.answered_by_id

      "the coach agreed on #{report.answered_at.in_time_zone.strftime('%a %-d %b, %-l:%M %P')}"
    end

    # The report that the coach didn't show up, of a lesson or a place in a class; nil without one.
    # by: who reported it, on a page about more than one student.
    def self.no_show(report, by: "the student")
      Row.new(at: report.reported_at, what: "Coach didn't show up, reported by #{by}", text: answer(report).upcase_first) if report
    end

    # A disagreement about a lesson or a place in a class; none without one. by: whose place, on a page about more than one.
    def self.disagreement(it, by: nil)
      return [] unless it

      files = it.files.map { Row.new(at: _1.attached_at, what: [ "File from the #{_1.side}", by ].compact.join(", "), text: _1.name) }
      [ Row.new(at: it.opened_at, what: [ "Disagreement opened by the #{it.side}", by ].compact.join(", "), text: it.reason),
        (Row.new(at: it.replied_at, what: [ "Reply", by ].compact.join(", "), text: it.reply) if it.replied_at),
        (Row.new(at: it.decided_at, what: [ "HiCoach's decision#{" (#{it.decided_by.name})" if it.decided_by}", by ].compact.join(", "), text: it.decision) if it.decided_at), *files ].compact
    end

    # Both, for a place in a class.
    def self.place(place, reported_by: "the student", by: nil)
      [ no_show(place.no_show_report, by: reported_by), *disagreement(place.disagreement, by: by) ].compact.sort_by(&:at)
    end

    def initialize(lesson)
      @lesson = lesson
    end

    def rows = (weather + no_shows + self.class.disagreement(@lesson.disagreement)).sort_by(&:at)

    private

    def weather
      played, asked = @lesson.weather_report, @lesson.student_weather_report
      [ (Row.new(at: played.reported_at, what: by_coach?(played) ? "Coach's weather report" : "Weather stop, from the student's report",
                 text: "Stopped at #{Copy.time(played.stopped_at)}: #{played.played_minutes} min played, " \
                       "#{played.unplayed_minutes} min not played#{waived(played)}") if played),
        (Row.new(at: asked.reported_at, what: "Student's weather report",
                 text: [ ("stopped at #{Copy.time(asked.stopped_at)}" if asked.stopped_at), self.class.answer(asked) ].compact.join(", ").upcase_first) if asked) ].compact
    end

    def no_shows
      [ self.class.no_show(@lesson.no_show_report),
        (Row.new(at: @lesson.student_no_show_at, what: "Student didn't show up, recorded by the coach",
                 text: "The coach's own record: the student isn't told of it, and the charge doesn't depend on it") if @lesson.student_no_show_at) ].compact
    end

    def by_coach?(report) = report.reported_by_id == @lesson.coach_profile.user_id

    def waived(report)
      report.waived_at ? "; #{report.waived_minutes} min waived by the coach" : ""
    end
  end
end
