require "test_helper"
require "support/at_once"

# Two people accept one lesson link for a new student. Whoever is told the lesson is theirs has their money held for it:
# a hold is let go for the other only while the lesson isn't booked, and booking it keeps the hold as it is.
class LessonLinkHoldLockTest < ActiveSupport::TestCase
  include AtOnce

  setup do
    params = { student: { new: true }, starts_at: t("2027-01-07 10:00").iso8601, duration_minutes: 60, repeats: false, place_chosen_by: "coach",
               location_name: "Condo court", court_booker: "student" }
    @link = LessonLinks::Create.new(mia, ActionController::Parameters.new(params), now: now).call
  end

  def held = CardPayment.where(status: "held").pluck(:payer_id, :amount_cents)

  # What each was told: :done, or why not.
  def confirm(user)
    told = LessonLinks::Confirm.new(LessonLink.find(@link.id), user, now: now, learner_name: user.name).call.then { :done }
  rescue Requests::Refused => e
    told = e.message
  ensure
    (@told ||= {})[user.name] = told
  end

  test "Ann accepts as her hold is being let go for Ben: one of them has the lesson, with their own money held" do
    Payments::PlaceHold.new(@link.first_lesson, now: now, payer: ann).call
    ben_stops_at(@bank, :release) { confirm(ann) }

    lesson = @link.first_lesson.reload
    assert_equal [ "confirmed", [ [ lesson.payer_id, 8000 ] ] ], [ lesson.status, held ]
    assert_equal :done, @told.delete(lesson.payer.name)
    assert_includes [ Copy.refusal("link_closed"), Copy.refusal("card_hold_unavailable") ], @told.values.sole
    assert_books "2027-01-07 13:00"
  end

  # Airwallex can take many seconds, and all of Mia's other bookings would wait with Ann.
  test "nobody else waits for Mia while Ann's hold is being let go" do
    Payments::PlaceHold.new(@link.first_lesson, now: now, payer: ann).call
    ben_stops_at(@bank, :release) { CoachLock.with(mia) { nil } }
    assert @free_meanwhile
  end

  test "Ben's press comes as Ann's lesson is being booked: her hold stays, and he reads that the link has closed" do
    Payments::PlaceHold.new(@link.first_lesson, now: now, payer: ann).call
    # Ben has looked, the link is open, and he is about to let her hold go.
    ben_stops_at(Payments::ReleaseHold, :new) { confirm(ann) }

    assert_equal({ "Ann Tan" => :done, "Ben Tan" => Copy.refusal("link_closed") }, @told)
    assert_equal [ [ @ann.id, 8000 ] ], held
    assert_books "2027-01-07 13:00"
  end

  # Ben accepts, and stops the first time he is about to call this. The block happens meanwhile: all of it, or as far as
  # it gets before it waits for him.
  def ben_stops_at(target, name, &meanwhile)
    @answers = Queue.new
    arrived, go = Queue.new, gate
    real = target.method(name)
    target.stub(name, lambda { |*args, **options|
      if Thread.current[:stops]
        Thread.current[:stops] = false
        arrived << true
        go.pop
      end
      real.call(*args, **options)
    }) do
      first = side do
        Thread.current[:stops] = true
        confirm(ben)
      end
      assert arrived.pop(timeout: 5), "Ben never got there"
      second = side(&meanwhile)
      wait_until("the other is done, or waits") { !second.alive? || waiting_for_a_row.positive? }
      @free_meanwhile = !second.alive?
      go << true
      answers(first, second)
    end
  end
end
