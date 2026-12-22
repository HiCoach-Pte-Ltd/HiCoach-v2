require "test_helper"

module Requests
  # Taking back a booking, or a weekly request, the coach hasn't answered (spec, "Student side":
  # taking back a booking, 9 Dec 2026). Sat 12 Dec 2026 8:45 am: Marcus asks Daniel for Sun 13 Dec
  # 9:00 am.
  class TakeBackTest < ActiveSupport::TestCase
    setup { CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000) }

    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)
    def marcus = users(:marcus)

    def book(*times, **options) = Book.new(marcus, coach, times: times, now: now, **options).call
    def take_back(record, by: marcus, at: now + 1.hour) = TakeBack.new(by, record, now: at).call
    def refused(record, **options) = assert_raises(Refused) { take_back(record, **options) }

    test "a booking taken back is cancelled free, however close it is, and leaves the coach's requests" do
      lesson = book(t("2026-12-13 09:00")).lessons.sole
      # 9:45 am: less than 24 hours before the lesson, inside Daniel's cancellation window.
      take_back(lesson)
      cancellation = lesson.reload.cancellation
      assert_equal [ "cancelled", "request_withdrawn", marcus, true, false ],
                   [ lesson.status, cancellation.reason, cancellation.cancelled_by, cancellation.inside_window, cancellation.charged? ]
      assert_not_includes Coach::Requests.waiting_bookings(coach), lesson
      assert_equal [ "booking_requested" ], Notification.where(lesson: lesson).pluck(:kind)

      assert_equal lesson, take_back(lesson), "a second tap answers as the first"
      assert_equal now + 1.hour, lesson.reload.cancellation.cancelled_at
      # The time can be asked for again.
      assert_equal 1, book(t("2026-12-13 09:00")).lessons.size
    end

    test "once the coach has answered there is nothing to take back" do
      lesson = book(t("2026-12-13 09:00")).lessons.sole
      AcceptBooking.new(coach, lesson, now: now + 10.minutes).call
      error = refused(lesson)
      assert_equal [ "not_waiting", "That request isn't waiting for an answer any more." ], [ error.code, error.message ]
      assert_equal "confirmed", lesson.reload.status
      assert_not TakeBack.open?(lesson, marcus)
    end

    test "only the person who asked takes it back" do
      lesson = book(t("2026-12-13 09:00")).lessons.sole
      assert TakeBack.open?(lesson, marcus)
      assert_not TakeBack.open?(lesson, users(:alex))
      assert_raises(ArgumentError) { take_back(lesson, by: users(:alex)) }
      assert_equal "waiting_for_coach", lesson.reload.status
    end

    test "a weekly request is taken back whole" do
      series = book(t("2026-12-16 07:00"), repeat: true).series.sole
      take_back(series)
      assert_equal "cancelled", series.reload.status
      assert_not_includes Coach::Requests.waiting_series(coach), series
      assert_equal "not_waiting", refused(series).code
      assert_equal "not_waiting", assert_raises(Refused) { AcceptSeries.new(coach, series, now: now + 2.hours).call }.code
    end

    test "the hold placed when it was asked for is let go" do
      give_card(marcus)
      with_payments do |fake|
        lesson = book(t("2026-12-13 09:00")).lessons.sole
        payment = lesson.card_payments.sole
        assert_equal "held", payment.status

        take_back(lesson)
        travel_to(now + 65.minutes) { CardHoldsJob.perform_now }
        assert_equal "released", payment.reload.status
        assert_includes fake.released, payment.intent_id
      end
    end
  end
end
