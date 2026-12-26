require "test_helper"

class NotificationTest < ActiveSupport::TestCase
  test "the kinds this slice records" do
    assert_equal %w[booking_accepted booking_declined time_taken request_expired series_accepted series_declined week_skipped
                    reschedule_proposed reschedule_accepted reschedule_declined lesson_cancelled_by_coach coach_holiday
                    cancellation_waived reschedule_withdrawn weather_reported weather_waived reschedule_lapsed
                    coach_holiday_removed coach_holiday_changed link_confirmed link_taken link_declined link_expired link_money_back class_joined class_taken
                    class_left class_left_by_parent class_cancelled class_too_few class_place_lost class_needs_approval class_unpaid
                    class_late_charge class_place_taken class_weather_stopped class_place_given class_place_missed class_place_open class_wait_ended class_terms_changed class_wait_passed class_every_week_open class_month_unpaid class_month_lost class_month_ending
                    price_rise price_drop lesson_price_lowered price_rise_cancelled rate_rise_for_new_bookings price_rise_kept lesson_hold_failed lesson_unpaid
                    lesson_needs_approval lesson_hold_lost lesson_card_missing card_stopped owed_marked_paid lesson_cancelled_by_student series_cancelled_by_student reschedule_requested booking_requested series_requested
                    lesson_charge_disputed lesson_dispute_returned lesson_dispute_lost payout_paid payout_failed distance_charge_changed
                    package_bought package_not_bought package_renews_soon package_renewed package_renewal_stopped package_renewal_declined package_renewal_waiting package_renewal_needs_approval
                    package_paid_back parent_joined parent_removed lesson_credit_given lesson_changed_by_parent student_holiday_set
                    student_holiday_removed student_holiday_changed calendar_event_restored calendar_access_lost calendar_quiet credit_extended credit_ends_soon lesson_changed_by_hicoach
                    student_weather_reported weather_report_accepted weather_report_declined
                    no_show_reported no_show_withdrawn no_show_accepted no_show_declined rain_before_lesson
                    lesson_disagreed lesson_disagreement_answered lesson_disagreement_files_added
                    lesson_disagreement_decided lesson_cancelled_account_off review_left lesson_booked_by_coach week_sent_as_link
                    package_charge_disputed package_dispute_returned package_dispute_lost package_payment_taken_back package_payment_given_back
                    fee_change fee_change_cancelled lesson_place_changed refund_failed lesson_link_sent
                    package_bought_by_you google_calendar_connected whatsapp_number_changed child_lesson_changed
                    lesson_not_paid_yet lesson_paid_later payout_held payout_released student_refund_failed refund_sent package_renewal_off
                    bank_account_changed package_money_back id_picture_needed], Notification::KINDS
  end

  test "defaults to in-app, unsent, unread, with empty data" do
    n = Notification.create!(user: users(:priya), kind: "booking_accepted")
    assert_equal [ "in_app", nil, nil, {} ], [ n.channel, n.sent_at, n.read_at, n.data ]
  end

  test "the channel is in-app, push or email" do
    assert Notification.new(user: users(:priya), kind: "booking_accepted", channel: "push").valid?
    refute Notification.new(user: users(:priya), kind: "booking_accepted", channel: "whatsapp").valid?
  end

  test "needs a user" do
    refute Notification.new(kind: "booking_accepted").valid?
  end
end
