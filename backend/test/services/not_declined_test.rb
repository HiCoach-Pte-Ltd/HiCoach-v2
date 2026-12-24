require "test_helper"

# "Your card was declined" is said only when a bank said no, not when something else ended the payment in the moment it
# was asked for: somebody else on the same lesson link, or a new card saved in another window. Sat 12 Dec 2026, 8:45 am.
class NotDeclinedTest < ActiveSupport::TestCase
  def now = Time.current
  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)
  def marcus = users(:marcus)

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    [ sarah, marcus ].each { give_card(_1) }
  end

  # A lesson on Wed 16 Dec for a new student: whoever accepts it first has it.
  def open_link
    params = ActionController::Parameters.new(student: { new: true, for_child: false }, starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60,
                                              repeats: false, place_chosen_by: "coach", location_name: "Condo court", court_booker: "student")
    @link = LessonLinks::Create.new(daniel, params, now: now).call
  end

  def accept(user) = LessonLinks::Confirm.new(LessonLink.find(@link.id), user, now: now, learner_name: user.name).call

  # What happens once, as Airwallex is first asked for this.
  def meanwhile(bank, asked, &happens)
    real = bank.method(asked)
    bank.define_singleton_method(asked) do |*args, **more|
      todo, happens = happens, nil
      todo&.call
      real.call(*args, **more)
    end
  end

  def refusal
    yield
    nil
  rescue Requests::Refused => e
    [ e.code, e.message ]
  end

  test "Marcus accepts the lesson as Sarah's card is asked: she reads that the link has closed" do
    open_link
    with_payments do |bank|
      meanwhile(bank, :create_payment) { accept(marcus) }
      assert_equal [ "link_closed", Copy.refusal("link_closed") ], refusal { accept(sarah) }
      assert_equal [ marcus.id, "confirmed" ], @link.first_lesson.reload.then { [ _1.payer_id, _1.status ] }
      assert_equal [ marcus.id ], CardPayment.where(status: "held").pluck(:payer_id)
    end
  end

  test "Marcus tries and his bank wants to approve it first: the lesson is still open, and Sarah has it at her first press" do
    open_link
    with_payments do |bank|
      meanwhile(bank, :create_payment) do
        bank.needs_action = true
        assert_equal "card_needs_approval", refusal { accept(marcus) }.first
        bank.needs_action = false
      end
      assert_equal :confirmed, accept(sarah).status
      assert_equal [ [ sarah.id, 8000 ] ], held
    end
  end

  test "Marcus's card is held just before Sarah's would be: his is let go, and her own pays for her lesson" do
    open_link
    with_payments do
      his_first(1) { assert_equal :confirmed, accept(sarah).status }
      assert_equal [ [ sarah.id, 8000 ] ], held
    end
  end

  test "Marcus's card is held first each time: Sarah is told to try again, and nothing of hers is held" do
    open_link
    with_payments do
      his_first(2) { assert_equal [ "card_hold_unavailable", Copy.refusal("card_hold_unavailable") ], refusal { accept(sarah) } }
      assert_equal "waiting_for_student", @link.first_lesson.reload.status
      assert_equal [ [ marcus.id, 8000 ] ], held
    end
  end

  # His bank took it where it should have held it, and Airwallex's message hasn't come: HiCoach hears of it as Sarah accepts.
  test "Marcus's bank took the money and nobody has heard yet: Sarah has the lesson at her first press, on her own card, and he has credit" do
    open_link
    with_payments do |bank|
      intent = Payments::Approval.new(@link.first_lesson, marcus, now: now).start.fetch(:intent_id)
      bank.approve(intent)
      bank.capture(intent, 8000)

      assert_equal :confirmed, accept(sarah).status
      assert_equal [ sarah.id, "confirmed" ], @link.first_lesson.reload.then { [ _1.payer_id, _1.status ] }
      assert_equal [ [ sarah.id, 8000 ] ], held
      assert_equal [ [ marcus.id, 60 ] ], CreditBatch.where(coach_profile: daniel).pluck(:payer_id, :minutes)
      assert_equal 1, Notification.where(user: marcus, kind: LessonLinks::MoneyBack::KIND).count
      assert_equal [ [ intent, 8000 ] ], bank.captured
    end
  end

  def held = CardPayment.where(status: "held").pluck(:payer_id, :amount_cents)

  # Marcus's card is held for the lesson just before Sarah's would be, this many times.
  def his_first(times, &)
    real = Payments::PlaceHold.method(:new)
    Payments::PlaceHold.stub(:new, lambda { |lesson, **more|
      real.call(lesson, now: now, payer: marcus).call if (times -= 1) >= 0
      real.call(lesson, **more)
    }, &)
  end

  # Saving another card ends the permission on the old one, so its bank says no from then on.
  def new_card
    sarah.payment_cards.active.each { _1.update!(status: "replaced", replaced_at: now) }
    sarah.payment_cards.create!(consent_id: "cst_new", brand: "visa", last4: "1111", expiry_month: 12, expiry_year: 2030, issuer_country: "SG")
  end

  def buy
    @offer ||= PackageLink.create!(coach_profile: daniel, package: Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500))
    Packages::Buy.new(@offer.reload, User.find(sarah.id), now: now).call
  end

  CHANGED = [ "package_card_changed", "Your card changed while you were paying, so nothing was bought. Try again to pay with the new one." ].freeze

  { "says no" => "issuer_declined", "says yes" => nil }.each do |bank_says, answer|
    test "Sarah saves another card as she buys a package, and the old one's bank #{bank_says}: nothing is taken, and trying again pays with the new one" do
      with_payments do |bank|
        meanwhile(bank, :confirm_hold) do
          new_card
          bank.decline_with = answer
        end
        assert_equal CHANGED, refusal { buy }
        assert_empty bank.captured + bank.held
        bank.decline_with = nil
        assert_equal "paid", buy.status
        assert_equal [ 95_500 ], bank.captured.map(&:last)
      end
    end
  end

  test "a card that was declined and not replaced is still declined" do
    open_link
    with_payments do |bank|
      bank.decline_with = "issuer_declined"
      assert_equal "card_declined", refusal { accept(sarah) }.first
      assert_equal "package_card_declined", refusal { buy }.first
    end
  end
end
