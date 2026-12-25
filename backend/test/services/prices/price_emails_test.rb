require "test_helper"

# What students are told and emailed when Daniel changes his tennis rate from S$80 an hour on Sat 12 Dec,
# 8:45 am (spec, "Price rises by email"). Weekly: Ravi on Mondays, Sarah Chen on Thursdays, and Chloe on
# Saturdays, paid by Lisa. Alex has a one-off lesson booked.
class PricesPriceEmailsTest < ActionMailer::TestCase
  include ActiveJob::TestHelper
  include SentAgain

  NOW = "2026-12-12 08:45".freeze
  CANCEL_FREE = "If you don't want the new price, you can cancel your weekly lessons free. Only a lesson already inside " \
                "Daniel's cancellation window is still charged.".freeze

  def daniel = coach_profiles(:daniel)
  def ravi = recurring_series(:ravi_mondays)

  setup do
    @tennis = CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
  end

  # The emails a change sends, by address. Emails of earlier changes are left out.
  def change(cents, at: NOW, **params)
    sent { travel_to(t(at)) { @lines = Prices::Change.new(daniel, @tennis.id, { hourly_rate_cents: cents, **params }, now: Time.current).call } }
  end

  # The code it is refused with.
  def refused(cents, at:, **params)
    travel_to(t(at)) { assert_raises(Requests::Refused) { Prices::Change.new(daniel, @tennis.id, { hourly_rate_cents: cents, **params }, now: Time.current).call }.code }
  end

  def sent(&)
    ActionMailer::Base.deliveries.clear
    perform_enqueued_jobs(&)
    ActionMailer::Base.deliveries.to_h { [ _1.to.sole, _1 ] }.tap { assert_equal ActionMailer::Base.deliveries.size, _1.size, "one email a person" }
  end

  def email(mails, user) = mails.fetch(users(user).email)
  def words(mail) = mail.text_part.body.to_s.squish

  test "a rise for a weekly lesson: the old and new rate, the day, and cancelling free" do
    mails = change(9000, applies_to: "all_series")
    mail = email(mails, :ravi_nair)
    assert_equal "Daniel's price for tennis is going up", mail.subject
    assert_includes words(mail), "Your weekly lesson on Mondays at 7:00 pm goes up from S$80 an hour to S$90 an hour from Sun 27 Dec."
    assert_includes words(mail), CANCEL_FREE
    assert_includes words(mail), "See your lessons: https://hicoach.app/lessons"
    assert_includes words(mail), "I no longer want to receive reminders: #{Emails.stop_url(users(:ravi_nair))}"
    assert_includes words(email(mails, :lisa)), "Chloe's weekly lesson on Saturdays at 11:00 am goes up"
    assert Notification.where(kind: "price_rise").all?(&:emailed_at)
  end

  test "an email that can't be queued: the coach's change stands, and the notice doesn't say an email went" do
    down = ->(*) { raise ActiveJob::EnqueueError }
    ReminderMailer.stub(:price_change, down) { assert_empty change(9000, applies_to: "all_series") }
    assert_equal 9000, @tennis.reload.hourly_rate_cents
    assert_not_empty @lines
    assert Notification.where(kind: "price_rise").any?
    assert Notification.where(kind: "price_rise").none?(&:emailed_at)
  end

  test "lessons already booked keep their price" do
    mail = email(change(9000), :alex)
    assert_equal "Daniel's rate for tennis has gone up", mail.subject
    assert_includes words(mail), "Daniel's rate for tennis is now S$90 an hour for new bookings. It was S$80 an hour. " \
                                 "Lessons you've already booked or asked for keep their price."
    assert_not_includes words(mail), "weekly"
  end

  test "a weekly lesson the rise doesn't reach: its student is told the coach kept the price" do
    mails = change(9000)
    assert_includes words(email(mails, :ravi_nair)),
                    "Daniel's rate for tennis is now S$90 an hour for new bookings. It was S$80 an hour. " \
                    "Daniel has kept your weekly lesson on Mondays at 7:00 pm at S$80 an hour."
    notice = Notification.find_by!(kind: "price_rise_kept", recurring_series: ravi)
    assert_equal [ users(:ravi_nair), 8000, 9000, nil ],
                 [ notice.user, *notice.data.values_at("rate_cents", "new_booking_rate_cents", "next_rate_cents") ]
    assert_includes @lines, "3 weekly lessons aren't changed. Their students have been told."
  end

  test "an earlier rise still to come is given, not a kept price" do
    change(8500, applies_to: "some_series", series_ids: [ ravi.id ])
    text = words(email(change(9000), :ravi_nair))
    assert_includes text, "Your weekly lesson on Mondays at 7:00 pm still goes up to S$85 an hour from Sun 27 Dec, as we told you before."
    assert_not_includes text, "has kept"
  end

  test "a weekly lesson already at the new rate or above is told nothing" do
    ravi.update!(rate_cents: 9500)
    assert_not change(9000).key?(users(:ravi_nair).email)
    assert_not Notification.exists?(recurring_series: ravi, kind: "price_rise_kept")
  end

  test "one email for one change, with weekly and one-off lessons together" do
    recurring_series(:sarah_chen_thursdays).update!(payer: users(:ravi_nair))
    lessons(:alex_next_sunday).update!(payer: users(:ravi_nair))
    text = words(email(change(9000, applies_to: "some_series", series_ids: [ ravi.id ]), :ravi_nair))
    assert_includes text, "Your weekly lesson on Mondays at 7:00 pm goes up"
    assert_includes text, "Daniel has kept Sarah's weekly lesson on Thursdays at 6:00 pm at S$80 an hour."
    assert_includes text, "Daniel has kept Sarah's weekly lesson on Thursdays at 6:00 pm at S$80 an hour. Other lessons you've already booked or asked for keep their price."
  end

  test "a rise called off is emailed, one email a person" do
    change(9000, applies_to: "all_series")
    recurring_series(:sarah_chen_thursdays).update!(payer: users(:ravi_nair))
    mails = sent { travel_to(t(NOW)) { Prices::Planned.new(daniel, now: Time.current).cancel!(PriceChange.sole.id) } }
    assert_equal [ users(:ravi_nair).email, users(:lisa).email ].sort, mails.keys.sort
    mail = email(mails, :ravi_nair)
    assert_equal "Daniel's price rise for tennis is off", mail.subject
    assert_includes words(mail), "The rise to S$90 an hour we told you about is off. Your weekly lesson on Mondays at 7:00 pm stays at S$80 an hour."
  end

  test "a drop isn't emailed, unless it takes back a rise the student was told of" do
    assert_empty change(7000, applies_to: "all_series")
    assert_equal 3, Notification.where(kind: "price_drop", emailed_at: nil).count

    change(9000, applies_to: "some_series", series_ids: [ ravi.id ])
    mails = change(6000, applies_to: "all_series")
    assert_equal [ users(:ravi_nair).email ], mails.keys
    assert_includes words(email(mails, :ravi_nair)), "The rise to S$90 an hour we told you about is off. " \
                                                     "Your weekly lesson on Mondays at 7:00 pm goes down to S$60 an hour from the next lesson."
  end

  test "a new rise in place of an earlier one says the earlier one is off" do
    change(9000, applies_to: "all_series")
    assert_includes words(email(change(9500, applies_to: "all_series"), :ravi_nair)),
                    "The rise to S$90 an hour we told you about is off. Your weekly lesson on Mondays at 7:00 pm goes up from " \
                    "S$80 an hour to S$95 an hour"
  end

  test "the same rise sent twice, as after a lost answer: everyone is told once, and the coach reads the same" do
    first = change(9000, applies_to: "all_series")
    assert_includes words(email(first, :ravi_nair)), "goes up from S$80 an hour to S$90 an hour from Sun 27 Dec."
    said = @lines.second
    assert_equal "3 weekly lessons go up to S$90 an hour from Sun 27 Dec. Their students have been told.", said

    assert_no_difference [ "Notification.count", "PriceChange.count" ] do
      assert_empty change(9000, at: "2026-12-12 08:46", applies_to: "all_series"), "nobody is emailed again"
    end
    assert_equal said, @lines.second
    assert_equal [ 8000, 9000, t("2026-12-27 00:00"), PriceChange.sole.id ],
                 ravi.reload.values_at(:rate_cents, :next_rate_cents, :next_rate_from, :price_change_id)
    assert_equal 9000, lessons(:ravi_nair_dec_28).reload.rate_cents
  end

  test "the same rise again after another rate: it takes that one's place, and everyone is told" do
    change(9000, applies_to: "all_series")
    change(9500, applies_to: "all_series")
    mails = change(9000, applies_to: "all_series")
    assert_includes words(email(mails, :ravi_nair)), "The rise to S$95 an hour we told you about is off. Your weekly lesson on Mondays at " \
                                                     "7:00 pm goes up from S$80 an hour to S$90 an hour from Sun 27 Dec."
    assert_equal 9, Notification.where(kind: "price_rise").count
  end

  test "the same rise again with a weekly lesson it hasn't reached: only that one's student is told" do
    change(9000, applies_to: "some_series", series_ids: [ ravi.id, recurring_series(:chloe_saturdays).id ])
    mails = change(9000, at: "2026-12-12 08:46", applies_to: "all_series")
    assert_equal [ users(:sarah_chen).email ], mails.keys
    assert_not_includes words(email(mails, :sarah_chen)), "is off"
    assert_equal %i[lisa ravi_nair sarah_chen].map { users(_1).id }.sort, Notification.where(kind: "price_rise").pluck(:user_id).sort
    assert_equal "3 weekly lessons go up to S$90 an hour from Sun 27 Dec. Their students have been told.", @lines.second
    earlier, later = PriceChange.order(:created_at).to_a
    assert_equal [ 2, 1 ], [ earlier, later ].map { _1.waiting_series.count }
    assert_equal t("2026-12-27 00:00"), later.rises_from
  end

  test "the same rise sent again after midnight, for the day it was saved for: the coach reads the same, and nothing moves" do
    midnight = "2026-12-13 00:01"
    asked = { applies_to: "all_series", starts_on: "2026-12-27" }
    change(9000, at: "2026-12-12 23:59", **asked)
    said = @lines.second
    assert_equal "3 weekly lessons go up to S$90 an hour from Sun 27 Dec. Their students have been told.", said

    assert_no_changes -> { every_row } do
      assert_empty change(9000, at: midnight, **asked)
      assert_equal said, @lines.second
      # Anything else needs its 14 days from now.
      assert_equal "rise_date", refused(9100, at: midnight, **asked)
      assert_equal "rise_date", refused(9000, at: midnight, **asked, starts_on: "2026-12-26")
      assert_equal "rise_date", refused(9000, at: midnight, **asked, applies_to: "new_bookings")
    end
    # Nor is a rise that has started pressed again.
    assert_equal "rise_date", refused(9000, at: "2026-12-27 00:01", **asked)
  end

  test "after midnight, a rise a weekly lesson wasn't told of, or that is off, isn't the same press" do
    change(9000, applies_to: "some_series", series_ids: [ ravi.id ], starts_on: "2026-12-27")
    asked = { at: "2026-12-13 00:01", starts_on: "2026-12-27" }
    assert_equal "rise_date", refused(9000, applies_to: "all_series", **asked)
    assert_nil recurring_series(:chloe_saturdays).reload.next_rate_cents

    travel_to(t("2026-12-13 00:01")) { Prices::Planned.new(daniel, now: Time.current).cancel!(PriceChange.sole.id) }
    assert_equal "rise_date", refused(9000, applies_to: "some_series", series_ids: [ ravi.id ], **asked)
    assert_nil ravi.reload.next_rate_cents
  end

  test "the same rise the next day starts a day later, so everyone is told of the new day" do
    change(9000, applies_to: "all_series")
    mails = change(9000, at: "2026-12-13 08:45", applies_to: "all_series")
    assert_includes words(email(mails, :ravi_nair)), "to S$90 an hour from Mon 28 Dec."
    assert_equal t("2026-12-28 00:00"), ravi.reload.next_rate_from
  end

  test "the same drop sent twice keeps one record" do
    change(7000, applies_to: "all_series")
    assert_no_difference([ "Notification.count", "PriceChange.count" ]) { change(7000, applies_to: "all_series") }
  end

  test "a rise that started today is the class's rate, not one to take back" do
    change(9000, applies_to: "all_series")
    mails = change(9500, at: "2026-12-27 00:30", applies_to: "some_series", series_ids: [ ravi.id ])
    text = words(email(mails, :ravi_nair))
    assert_includes text, "goes up from S$90 an hour to S$95 an hour"
    assert_not_includes text, "is off"
    assert_equal 9000, lessons(:ravi_nair_dec_28).reload.rate_cents
  end

  # The mail server is silent, so the emails of every change wait and leave together.
  def after_an_outage
    yield
    sent { perform_enqueued_jobs }.transform_values { words(_1) }
  end

  def changes(cents, at, **params) = travel_to(t(at)) { Prices::Change.new(daniel, @tennis.id, { hourly_rate_cents: cents, **params }, now: Time.current).call }

  test "a rate that was put back while the email waited: nobody reads that it has gone up" do
    assert_empty(after_an_outage { changes(9000, NOW) and changes(8000, "2026-12-12 09:20") })
  end

  test "a rate that changed twice while the emails waited: only the last one is told" do
    mails = after_an_outage { changes(9000, NOW) and changes(9500, "2026-12-12 09:20") }
    assert_includes mails.fetch(users(:alex).email), "Daniel's rate for tennis is now S$95 an hour for new bookings."
    assert_includes mails.fetch(users(:ravi_nair).email), "has kept your weekly lesson on Mondays at 7:00 pm at S$80 an hour"
  end

  test "up, down and up again to the same rate while the emails waited is one email" do
    mails = after_an_outage { changes(9000, NOW) and changes(8000, "2026-12-12 09:20") and changes(9000, "2026-12-12 09:40") }
    assert_includes mails.fetch(users(:alex).email), "is now S$90 an hour for new bookings"
  end

  test "a weekly lesson's rise called off while the email waited: only that it is off" do
    mails = after_an_outage { changes(9000, NOW, applies_to: "all_series") and changes(8000, "2026-12-12 09:20", applies_to: "all_series") }
    assert_includes mails.fetch(users(:ravi_nair).email), "The rise to S$90 an hour we told you about is off."
  end

  test "a weekly lesson cancelled, or the emails stopped, while the email waited: no email" do
    mails = after_an_outage do
      changes(9000, NOW, applies_to: "all_series")
      ravi.update!(status: "cancelled")
      users(:lisa).update!(reminder_emails_stopped_at: t("2026-12-12 09:00"))
    end
    assert_not mails.key?(users(:ravi_nair).email)
    assert_not mails.key?(users(:lisa).email)
  end

  test "someone who stopped the emails gets none, and still has the notice in the app" do
    users(:ravi_nair).update!(reminder_emails_stopped_at: Time.current)
    assert_not change(9000, applies_to: "all_series").key?(users(:ravi_nair).email)
    assert_nil Notification.find_by!(kind: "price_rise", user: users(:ravi_nair)).emailed_at
  end
end
