require "test_helper"
require "support/words_match_money"

# What each side reads before a weather or no-show report is sent or answered, against what the answer
# then does to the money and the credit.
class ReportsWordsMatchMoneyTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include WordsMatchMoney

  BEFORE = "2026-12-17 09:30".freeze
  DURING = "2026-12-17 10:40".freeze
  STOPPED = "2026-12-17 10:20".freeze

  # Each way: does it, and returns what each side was told first.
  WAYS = {
    "the coach reports weather" => lambda do
      at(DURING) do |now|
        stop = Coach::WeatherOptions.new(coach, lesson, now: now).call[:stop_times].find { _1[:label] == "10:20 am" }
        Weather::Report.new(coach, lesson, stopped_at: t(STOPPED), now: now).call
        [ stop[:lines].join(" ") ]
      end
    end,
    "the student reports weather and the coach agrees" => lambda do
      at(DURING) do |now|
        page = Student::WeatherPage.new(lesson, now: now)
        student = [ page.intro_lines.first, page.choices.find { _1.time == "10:20 am" }.back ].compact.join(" ")
        Weather::StudentReport.new(sarah, lesson, stopped_at: t(STOPPED), now: now).call
        [ student, agree_weather(now) ]
      end
    end,
    "the student asks before the lesson and the coach agrees before it" => lambda do
      at(BEFORE) { |now| [ ask_before(now), agree_weather(now) ] }
    end,
    "the student asks before the lesson and the coach agrees during it" => lambda do
      # Agreed to this late the lesson isn't cancelled, but all of it comes back the same: the student's page says the first.
      student = at(BEFORE) { |now| ask_before(now) }
      [ student.sub("the lesson is cancelled for the weather", ""), at(DURING) { |now| agree_weather(now) } ]
    end,
    "the coach didn't show up and agrees" => lambda do
      at(DURING) do |now|
        student = Student::NoShowPage.new(lesson, sarah).intro_lines.first
        NoShows::Report.new(sarah, lesson, now: now).call
        coach_reads = Coach::LessonDetailLines.no_show(lesson.no_show_report, payer: "Sarah")
        NoShows::Answer.new(lesson, agree: true, now: now, by: coach.user).call
        [ student, coach_reads ]
      end
    end,
    "the coach says the lesson went ahead" => lambda do
      at(DURING) do |now|
        student = Student::NoShowPage.new(lesson, sarah).intro_lines.find { _1.include?("went ahead") }
        NoShows::Report.new(sarah, lesson, now: now).call
        NoShows::Answer.new(lesson, agree: false, now: now, by: coach.user).call
        [ student || "Nothing is charged." ]
      end
    end
  }.freeze

  WAYS.each do |way, act|
    test "#{way}: the words match" do
      wrong = PAID.keys.flat_map { |paid| check(paid, act) }
      assert_empty wrong, wrong.join("\n")
    end
  end

  private

  def at(time, &block) = travel_to(t(time)) { instance_exec(t(time), &block) }

  def ask_before(now)
    Student::WeatherPage.new(lesson, now: now).intro_lines.first.tap { Weather::StudentReport.new(sarah, lesson, stopped_at: nil, now: now).call }
  end

  def agree_weather(now)
    Coach::LessonDetailLines.student_weather(lesson.student_weather_report, payer: "Sarah", now: now)
                            .tap { Weather::AnswerStudentReport.new(lesson, agree: true, now: now, by: coach.user).call }
  end

  # The sentences that say something other than what happened.
  def check(paid, act)
    wrong = []
    ActiveRecord::Base.transaction(requires_new: true) do
      with_payments do
        book(**PAID[paid])
        said = instance_exec(&act)
        settle(@lesson.ends_at)
        did = outcome([ @lesson ], @lesson.starts_at)
        given = CreditBatch.where(lesson_id: @lesson.id).sum(:minutes)
        used = CreditUse.where(lesson_id: @lesson.id, status: "used").sum(:minutes)
        wrong = said.reject { |line| true_of?(line, taken: did[:cents] + used, given: given, cancelled: lesson.status == "cancelled") }
                    .map { "#{paid}: did #{did}, #{lesson.status}: #{_1}" }
      end
      raise ActiveRecord::Rollback
    end
    @sarah = nil
    wrong
  end

  # Each thing a sentence says, when it says it.
  def true_of?(line, taken:, given:, cancelled:)
    charged = if line.match?(/isn't charged|othing is charged/) then false
    elsif line.match?(/is charged in full|still charged|credit is (?:still )?used/) then true
    end
    back = line[/((?:\d+ h )?(?:\d+ min )?)of credit (?:to book|back)/, 1] || line[/whole (\d+ h) comes back/, 1] || line[/(\d+ min) back/, 1]
    [ charged.nil? || charged == taken.positive?, back.nil? || minutes(back) == given,
      cancelled || !line.include?("lesson is cancelled") ].all?
  end
end
