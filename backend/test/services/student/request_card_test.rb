require "test_helper"

module Student
  class RequestCardTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def today = lessons(:chloe_today)

    def request(**attributes)
      RescheduleRequest.create!({ lesson: today, requested_by: users(:daniel), scope: "this_lesson",
                                  new_starts_at: t("2026-12-13 09:00"), new_ends_at: t("2026-12-13 10:00"),
                                  created_at: t("2026-12-12 08:00") }.merge(attributes))
    end

    def card = RequestCard.for(today, users(:lisa), now: now)

    test "no card without a request from the coach waiting" do
      assert_nil card
      request(requested_by: users(:lisa))
      assert_nil card
      RescheduleRequest.update_all(status: "declined")
      request(status: "declined")
      assert_nil card
    end

    test "no card for anyone but the person who pays, or once the lesson has started" do
      request
      assert_nil RequestCard.for(today, users(:alex), now: now)
      assert_nil RequestCard.for(today, users(:lisa), now: t("2026-12-12 11:00"))
    end

    LATE = "The new time is less than 24 hours away: once you accept, you pay for the lesson even if you cancel."

    # The lesson of Sat 19 Dec, a week away, asked to be on Sat 12 or Sun 13 Dec.
    def late_line(*times, user: users(:lisa))
      dec_19 = lessons(:chloe_dec_19).reload
      asked = RescheduleRequest.create!(lesson: dec_19, requested_by: users(:daniel), scope: "this_lesson",
                                        new_starts_at: t(times.first), new_ends_at: t(times.first) + 1.hour)
      times.each { asked.reschedule_request_times.create!(starts_at: t(_1), ends_at: t(_1) + 1.hour) } if times.many?
      RequestCard.for(dec_19, user, now: now).lines.last
    ensure
      asked&.destroy!
    end

    test "a new time past free cancelling says that cancelling is then paid for" do
      assert_equal LATE, late_line("2026-12-12 18:00")
      assert_equal "Moving a lesson is free.", late_line("2026-12-13 09:00")
      assert_equal LATE.sub("The new time is", "For a time"), late_line("2026-12-12 18:00", "2026-12-14 18:00")
      GuardianLink.create!(parent: users(:marcus), learner: learners(:chloe))
      assert_equal LATE.sub("you pay", "Lisa pays"), late_line("2026-12-12 18:00", user: users(:marcus))
    end

    test "a new time exactly 24 hours away can still be cancelled free, so nothing is said about paying" do
      assert_equal "Moving a lesson is free.", late_line("2026-12-13 08:45")
      assert_equal LATE, late_line("2026-12-13 08:44")
    end

    test "nothing about paying for a lesson that costs nothing, or one that can't be cancelled free already" do
      lessons(:chloe_dec_19).update!(rate_cents: 0)
      assert_equal "Moving a lesson is free.", late_line("2026-12-12 18:00")
      request(new_starts_at: t("2026-12-12 18:00"), new_ends_at: t("2026-12-12 19:00"))
      assert_equal "Moving a lesson is free.", card.lines.last
    end

    test "a coach whose free cancelling ends the night before has it said that way" do
      lessons(:chloe_dec_19).update!(cancellation_night_before_minute: 20 * 60)
      assert_equal LATE.sub("less than 24 hours away", "past free cancelling, 8 pm the night before"), late_line("2026-12-12 18:00")
    end

    test "a change until a date says when the lessons go back, and names the weeks left out or moved" do
      r = request(scope: "until", until_on: Date.new(2027, 1, 2))
      r.reschedule_request_weeks.create!(usual_starts_at: t("2026-12-19 11:00"), choice: "skip")
      r.reschedule_request_weeks.create!(usual_starts_at: t("2027-01-02 11:00"), choice: "move",
                                         new_starts_at: t("2027-01-04 18:00"), new_ends_at: t("2027-01-04 19:00"))
      assert_equal "Daniel asks to change the weekly lesson", card.title
      assert_equal [ "From Sun 13 Dec until Sun 3 Jan, every Sun at 9:00 am. After that, back to Saturdays at 11:00 am.",
                     "No lesson in the week of Sat 19 Dec: Daniel isn't free at the new time.",
                     "The lesson of the week of Sat 2 Jan is at Mon 4 Jan, 6:00 pm instead.",
                     "If you don't answer by Sat 12 Dec, 11:00 am, the lesson stays on Sat 12 Dec, 11:00 am.",
                     "Moving a lesson is free." ], card.lines
      assert_equal [ [ "Sun 13 Dec, 9:00 am", "2026-12-13T09:00:00+08:00", true ] ], card.choices.map { [ _1.label, _1.starts_at, _1.free ] }
      assert_equal "Accept", card.accept_label(card.choices.first)
    end

    test "a change to an earlier weekday names the first new lesson, not the one that moves" do
      dec_19 = lessons(:chloe_dec_19)
      change = lambda do |**attributes|
        ChangeLines.change(RescheduleRequest.new(lesson: dec_19, new_starts_at: t("2026-12-16 19:00"), **attributes))
      end
      assert_equal "From Wed 16 Dec, every Wed at 7:00 pm.", change.call(scope: "all_later")
      assert_equal "From Wed 16 Dec until Wed 30 Dec, every Wed at 7:00 pm. After that, back to Saturdays at 11:00 am.",
                   change.call(scope: "until", until_on: Date.new(2027, 1, 2))
    end
  end
end
