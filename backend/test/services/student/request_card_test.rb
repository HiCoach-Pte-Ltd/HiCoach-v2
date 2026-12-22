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

    test "a change until a date says when the lessons go back, and names the weeks left out or moved" do
      r = request(scope: "until", until_on: Date.new(2027, 1, 2))
      r.reschedule_request_weeks.create!(usual_starts_at: t("2026-12-19 11:00"), choice: "skip")
      r.reschedule_request_weeks.create!(usual_starts_at: t("2027-01-02 11:00"), choice: "move",
                                         new_starts_at: t("2027-01-04 18:00"), new_ends_at: t("2027-01-04 19:00"))
      assert_equal "Daniel asks to change the weekly lesson", card.title
      assert_equal [ "From Sun 13 Dec until Sun 3 Jan, every Sun at 9:00 am. After that, back to Saturdays at 11:00 am.",
                     "No lesson in the week of Sat 19 Dec: Daniel isn't free at the new time.",
                     "The lesson of the week of Sat 2 Jan is at Mon 4 Jan, 6:00 pm instead.",
                     "If you don't answer by Sat 12 Dec, 11:00 am, the lesson stays at Sat 12 Dec, 11:00 am.",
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
