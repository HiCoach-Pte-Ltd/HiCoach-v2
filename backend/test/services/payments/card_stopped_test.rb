require "test_helper"

# The person whose saved card HiCoach can't charge any more is told at once what they lose without a new one, and by when.
class PaymentsCardStoppedTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    travel_to t("2026-12-12 08:45")
    Payments.gateway = Payments::Fake.new
    Lesson.where(payer: lisa).update_all(status: "cancelled")
  end
  teardown { Payments.gateway = nil }

  def lisa = users(:lisa)

  # Chloe's hour with Daniel, S$80, which her mother Lisa pays for by card.
  def lesson(day, **attributes)
    starts_at = t("#{day} 09:00")
    create_confirmed(learner: :chloe, payer: lisa, starts_at: starts_at, ends_at: starts_at + 1.hour, **attributes)
  end

  # Chloe's place in a class on Tue 22 Dec, 8:00 am.
  def class_place
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-22T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4, min_students: 1,
               title: "Beginners' clinic", rates: (1..4).map { { students: _1, hourly_rate_cents: 5000 } } }
    group_class = GroupClasses::Create.new(coach_profiles(:daniel), ActionController::Parameters.new(params), now: Time.current).call
    GroupClassPlace.create!(group_class: group_class, learner: learners(:chloe), payer: lisa)
  end

  def stop(card)
    card.update!(status: "disabled", replaced_at: Time.current)
    Payments::CardStopped.tell(card, now: Time.current)
  end

  def told = Notification.where(kind: "card_stopped")
  def emails = ActionMailer::Base.deliveries

  test "one lesson: what is lost, by when and where to add a card, and it is lost at that time and not before" do
    card = give_card(lisa)
    booked = lesson("2026-12-22")
    perform_enqueued_jobs { stop(card) }

    notice = told.sole
    message = Push::Words.for(notice)
    assert_equal lisa, notice.user
    assert_equal [ "Add a new card to keep Chloe's lesson on Tue 22 Dec",
                   "HiCoach can't charge your card any more (Visa ending 4242). " \
                   "Add a new one by Mon 21 Dec, 9:00 am, or Chloe's lesson with Daniel on Tue 22 Dec, 9:00 am is cancelled.",
                   "https://hicoach.app/account/card" ], [ message.title, message.body, message.address ]
    assert_equal [ [ lisa.email ], message.title ], [ emails.last.to, emails.last.subject ]

    { "2026-12-21 08:59" => "confirmed", "2026-12-21 09:00" => "cancelled" }.each do |at, status|
      travel_to t(at)
      CardHoldsJob.perform_now
      assert_equal status, booked.reload.status, at
    end
  end

  test "an email that left late says the lesson's time by now, and none goes once the time to add a card has passed" do
    card = give_card(lisa)
    booked = lesson("2026-12-14")
    stop(card)
    booked.update!(starts_at: t("2026-12-22 09:00"), ends_at: t("2026-12-22 10:00"))
    travel_to t("2026-12-13 09:01")
    assert_not Emails::Urgent.settled?(told.sole)
    assert_includes Emails::Urgent.message(told.sole).lines.last, "Add a new one by Mon 21 Dec, 9:00 am, or Chloe's lesson with Daniel on Tue 22 Dec, 9:00 am"
    travel_to t("2026-12-21 09:00")
    assert Emails::Urgent.settled?(told.sole)
  end

  test "someone moved from the old app reads this one at once, and the daily reminder starts the next morning" do
    V1Import.create!(v1_table: "users", v1_id: SecureRandom.uuid, v2_table: "users", v2_id: lisa.id)
    card = give_card(lisa)
    lesson("2026-12-16")
    stop(card)
    asked = -> { Notification.where(user: lisa, kind: %w[card_stopped lesson_card_missing]).order(:created_at).pluck(:kind) }

    { "2026-12-12 08:50" => %w[card_stopped], "2026-12-13 09:55" => %w[card_stopped],
      "2026-12-13 10:00" => %w[card_stopped lesson_card_missing] }.each do |at, kinds|
      travel_to t(at)
      CardHoldsJob.perform_now
      assert_equal kinds, asked.call, at
    end
  end

  test "several: the soonest three are named, a class place among them, and the rest are counted" do
    card = give_card(lisa)
    class_place
    %w[2027-01-12 2026-12-22 2026-12-29 2027-01-05].each { lesson(_1) }
    stop(card)

    assert_equal "Add a new card to keep 5 bookings", told.sole.title
    assert_equal "HiCoach can't charge your card any more (Visa ending 4242). These bookings need a new one: " \
                 "Chloe's place in Beginners' clinic with Daniel on Tue 22 Dec, 8:00 am is given up if there is no card by " \
                 "#{Copy.day_time(Payments::ClassHold.deadline(GroupClass.last))}. " \
                 "Chloe's lesson with Daniel on Tue 22 Dec, 9:00 am is cancelled if there is no card by Mon 21 Dec, 9:00 am. " \
                 "Chloe's lesson with Daniel on Tue 29 Dec, 9:00 am is cancelled if there is no card by Mon 28 Dec, 9:00 am. " \
                 "2 later bookings need it too.", told.sole.body
  end

  test "nobody is told of a lesson that is safe: held, paid with credit, sent as a link with no card, or past its deadline" do
    card = give_card(lisa)
    lesson("2026-12-15").card_payments.create!(payer: lisa, payment_card: card, status: "held", amount_cents: 8000, held_at: Time.current)
    lesson("2026-12-16", reserved_credit_minutes: 60)
    lesson("2026-12-13", starts_at: t("2026-12-13 08:00"), ends_at: t("2026-12-13 09:00"))
    series = recurring_series(:chloe_saturdays)
    series.update!(coach_confirmed_at: Time.current)
    lesson("2026-12-22", recurring_series: series, series_usual_starts_at: t("2026-12-22 09:00"))
    lesson("2026-12-23", status: "waiting_for_coach")
    stop(card)
    assert_empty told
  end

  test "nor of a place in a class whose money is held already" do
    card = give_card(lisa)
    class_place.card_payments.create!(payer: lisa, payment_card: card, status: "held", amount_cents: 5000, held_at: Time.current)
    stop(card)
    assert_empty told
  end

  test "of lessons that came from the old app, those it says are cancelled are cancelled, and the others go ahead" do
    now = Time.current
    V1Import.create!(v1_table: "users", v1_id: SecureRandom.uuid, v2_table: "users", v2_id: lisa.id, created_at: now)
    moved = [ 20, 30, 40, 50, 60 ].map do |hours|
      create_confirmed(learner: :chloe, payer: lisa, starts_at: now + hours.hours, ends_at: now + (hours + 1).hours).tap do |booked|
        V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: booked.id, created_at: now, booked_for: booked.starts_at)
      end
    end
    stop(give_card(lisa))
    said = told.sole.data["bookings"].pluck("lesson_id")
    moved.each do |booked|
      travel_to(booked.starts_at - 1.hour)
      CardHoldsJob.perform_now
    end
    assert_equal moved.select { _1.reload.status == "cancelled" }.map(&:id), said
    assert_includes said, moved.last.id
  end

  test "nor anybody whose account is switched off" do
    card = give_card(lisa)
    lesson("2026-12-22")
    lisa.update_columns(switched_off_at: Time.current)
    stop(card)
    assert_empty told
  end

  test "an email whose turn comes late names only the bookings that still need a card" do
    card = give_card(lisa)
    lesson("2026-12-22")
    off = lesson("2026-12-29")
    stop(card)
    off.update_columns(status: "cancelled")
    ReminderMailer.urgent(Notification.find(told.sole.id)).deliver_now
    assert_equal "Add a new card to keep Chloe's lesson on Tue 22 Dec", emails.last.subject
  end

  test "an email whose turn comes late isn't sent once there is a new card, or nothing booked needs one" do
    card = give_card(lisa)
    booked = lesson("2026-12-22")
    stop(card)
    sent = -> { assert_difference(-> { emails.size }, _1) { ReminderMailer.urgent(Notification.find(told.sole.id)).deliver_now } }
    sent.(1)
    new_card = give_card(lisa)
    sent.(0)
    new_card.destroy!
    booked.update_columns(status: "cancelled")
    sent.(0)
  end
end
