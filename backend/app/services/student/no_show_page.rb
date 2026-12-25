module Student
  # The page that reports that the coach didn't show up, hicoach.app/home/lessons/<id>/no-show (spec,
  # "Weather reports, coach no-show and contests", Joshua, 10 Dec 2026). Every sentence is written
  # here; the view shows it as given.
  class NoShowPage
    TAKEN_BACK_NOTICE = "Your report is taken back. The lesson goes on as booked.".freeze

    # After the report is made.
    def self.done_notice(lesson, phone: true)
      coach = Copy.first_name(lesson.coach_profile.user.name)
      "#{coach} has your report. #{AnswerLine.words(coach, phone: phone)}"
    end

    # What the lesson's money does when the coach agrees or doesn't answer, on this page and on the lesson's, for this login.
    def self.money(lesson, user)
      return "HiCoach gives back what was paid for it in the old app" if lesson.paid_in_old_app

      Payments::TakenEarly.back_clause(lesson, now: Time.current, for_payer: lesson.payer_id == user.id) || "nothing is charged"
    end

    # Refuses (not_reportable, as NoShows::Report does) unless a no-show can be reported on the lesson now.
    # hicoach.app's page goes back to the lesson instead; the app's API says why.
    def self.check_open!(lesson, now:)
      return if NoShows::Report.open?(lesson, now: now)

      raise Requests::Refused.new("not_reportable", Copy.refusal("no_show_not_reportable"))
    end

    def initialize(lesson, user)
      @lesson = lesson
      @user = user
    end

    def back_path = "/home/lessons/#{@lesson.id}"
    def path = "#{back_path}/no-show"
    def title = "#{coach_first_name} didn't show up?"

    # Which lesson, under the title: "Tennis lesson with Daniel, Sat 12 Dec, 11:00 am".
    def line = "#{App::Words.lesson(@lesson)}, #{Copy.day_time(@lesson.starts_at)}"

    def intro_lines
      [ "#{coach_first_name} is asked whether this is right, and can answer until #{answer_by_words}. If #{coach_first_name} " \
        "agrees or doesn't answer, the lesson is cancelled and #{self.class.money(@lesson, @user)}.",
        (PromoCodes::Uses.keeps_line(@lesson, now: Time.current) if @lesson.payer_id == @user.id),
        ("If #{coach_first_name} says the lesson went ahead, #{Copy.full_charge(@lesson, now: Time.current)}." unless Lessons::Payment.new(@lesson, now: Time.current).nothing_to_pay?),
        "If #{coach_first_name} turns out to be late, you can take this back." ].compact
    end

    def button = "Yes, report it"
    def keep_label = "Back to the lesson"

    private

    def coach_first_name = Copy.first_name(@lesson.coach_profile.user.name)
    def answer_by_words = NoShowReport.new(lesson: @lesson).answer_by_words
  end
end
