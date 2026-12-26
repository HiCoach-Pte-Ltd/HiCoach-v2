require "test_helper"

# Promo codes (spec, "Promo codes", the rules of 21 Dec 2026; slice 11, piece 11): HiCoach's codes as staff
# make them, and whether a typed code can be used (PromoCodes::Find).
class PromoCodesTest < ActiveSupport::TestCase
  setup { travel_to(t("2026-12-21 10:00")) }

  def daniel = coach_profiles(:daniel)
  def mei = coach_profiles(:mei)
  def tennis = sports(:tennis)
  def lisa = users(:lisa)

  # A member of staff who approves payouts: HiCoach's codes are theirs to make and stop.
  def sam
    @sam ||= User.create!(email: "sam@hicoach.app", name: "Sam Staff").tap do
      StaffMember.create!(email: _1.email, user: _1, approves_payouts: true)
    end
  end

  def make(**fields)
    PromoCodes.create_hicoach!(staff: sam, code: "summer 10", kind: "percent", value: "50", weekly: "first", **fields)
  end

  def find(typed = "SUMMER10", coach: daniel, payer: lisa, starts_at: t("2027-01-05 10:00"), **rest)
    PromoCodes::Find.call(typed: typed, coach: coach, sport: tennis, payer: payer, starts_at: starts_at, **rest)
  end

  def refusal(...) = assert_raises(PromoCodes::Refused) { find(...) }.message

  test "a code is kept in capitals without spaces, and found however it is typed" do
    code = make
    assert_equal "SUMMER10", code.code
    assert_equal 50, code.percent_off
    assert_nil code.amount_off_cents
    assert_equal 1, code.weekly_weeks
    assert code.hicoach?
    assert_equal "50% off", code.discount_words
    assert_equal code, find(" Summer10 ")
    assert_equal code, find("summer\u00A010\u200B"), "the spaces a paste brings"
    assert_equal code, find("summer 10", coach: mei)
  end

  test "a code is a percentage or an amount, never both" do
    amount = make(code: "TENOFF", kind: "amount", value: "10.50", weekly: "weeks", weeks: "4")
    assert_equal 1050, amount.amount_off_cents
    assert_nil amount.percent_off
    assert_equal 4, amount.weekly_weeks
    assert_equal "S$10.50 off", amount.discount_words
    assert_equal 8000, make(code: "MOST", kind: "amount", value: "80").amount_off_cents, "S$80 itself is allowed"
    assert_nil make(code: "ALWAYS", weekly: "every").weekly_weeks
    assert_raises(ActiveRecord::StatementInvalid) { amount.update_columns(percent_off: 10) }
  end

  test "what staff typed wrong is refused in words, and nothing is saved" do
    { { code: "abc" } => "A code is 4 to 20 letters and digits.",
      { code: "50%OFF" } => "A code is 4 to 20 letters and digits.",
      { value: "0" } => "The percentage is a whole number from 1 to 100.",
      { value: "101" } => "The percentage is a whole number from 1 to 100.",
      { kind: "amount", value: "ten" } => "The amount is in dollars, like 10 or 10.50.",
      { kind: "amount", value: "0" } => "The amount is in dollars, like 10 or 10.50.",
      { kind: "amount", value: "80.01" } => "HiCoach pays at most S$80 for each lesson. Type 80 or less.",
      { kind: "both" } => "Pick a percentage or an amount.",
      { weekly: "weeks", weeks: "0" } => "The number of weeks is from 1 to 52.",
      { weekly: nil } => "Pick which lessons of a weekly lesson get the discount.",
      { coaches: "daniel-reyes, nobody-here" } => "No coach has the booking page name nobody-here.",
      { lessons_from: "2027-02-01", lessons_to: "2027-01-01" } => "The last lesson day can't be before the first.",
      { from_time: "18:00", to_time: "09:00" } => "The latest start can't be before the earliest.",
      { max_uses: "0" } => "The total limit is a whole number, 1 or more.",
      { lessons_to: "2026-12-20" } => "The last lesson day has passed. Pick today or later.",
      { ends_on: "2026-12-20" } => "The last day has passed. Pick today or later.",
      { sport_ids: [ tennis.id, SecureRandom.uuid ] } => "Pick the sports again."
    }.each do |fields, words|
      assert_equal words, assert_raises(Admin::Refused) { make(**fields) }.message
    end
    assert_equal 0, PromoCode.count

    assert make(ends_on: "2026-12-21"), "today can be the last day"
    assert_equal "SUMMER10 is already a code.", assert_raises(Admin::Refused) { make(code: "Summer10") }.message
  end

  test "only the staff who approve payouts make or stop a HiCoach code" do
    words = "Only staff named to approve payouts can make or stop a HiCoach code."
    code = make
    StaffMember.find_by!(user: sam).update!(approves_payouts: false)
    assert_equal words, assert_raises(Admin::Refused) { make(code: "OTHER10") }.message
    assert_equal words, assert_raises(Admin::Refused) { PromoCodes.stop_hicoach!(code, staff: sam) }.message
    assert_nil code.reload.stopped_at
    assert_equal [ "SUMMER10" ], PromoCode.pluck(:code)
  end

  test "a coach's own code with the same word doesn't stop HiCoach making one" do
    PromoCode.create!(code: "SUMMER10", coach_profile: daniel, percent_off: 10)
    assert make.hicoach?
  end

  test "the word is kept as letters and digits in capitals, whoever writes the row" do
    assert_raises(ActiveRecord::StatementInvalid) { PromoCode.create!(code: "summer10", percent_off: 10) }
  end

  test "a code nobody made, a stopped code and one past its last day are refused" do
    assert_equal "NOPE isn't a code we know. Check the spelling.", refusal("nope")
    assert_equal "That isn't a code we know. Check the spelling.", refusal("  ")
    assert_equal "That isn't a code we know. Check the spelling.", refusal("x" * 5000), "what was typed isn't read back"

    code = make(ends_on: "2026-12-24")
    assert_equal code, find(now: t("2026-12-24 23:59"))
    assert_equal "SUMMER10 has ended.", refusal(now: t("2026-12-25 00:00"))

    PromoCodes.stop_hicoach!(code, staff: sam)
    assert_equal "SUMMER10 has ended.", refusal
    stopped_at = code.reload.stopped_at
    travel 1.hour
    PromoCodes.stop_hicoach!(code, staff: sam)
    assert_equal stopped_at, code.reload.stopped_at
  end

  test "a lesson's code is never looked up without the lesson's start" do
    make
    assert_raises(ArgumentError) { PromoCodes::Find.call(typed: "SUMMER10", coach: daniel, sport: tennis, payer: lisa) }
  end

  test "a code limited to some coaches, sports, lesson days or start times refuses the others" do
    golf = Sport.create!(name: "Golf")
    make(coaches: "Daniel-Reyes", sport_ids: [ tennis.id ], lessons_from: "2027-01-04", lessons_to: "2027-01-31",
         from_time: "09:00", to_time: "17:00")
    assert find(starts_at: t("2027-01-04 09:00"))
    assert_equal "SUMMER10 is for lessons that start from 9:00 am until 5:00 pm.", refusal(starts_at: t("2027-01-04 00:30")),
                 "half past midnight in Singapore is the first day"
    assert find(starts_at: t("2027-01-31 17:00"))
    assert_equal "SUMMER10 can't be used with this coach.", refusal(coach: mei)
    assert_equal "SUMMER10 can't be used for golf.",
                 assert_raises(PromoCodes::Refused) {
                   PromoCodes::Find.call(typed: "SUMMER10", coach: daniel, sport: golf, payer: lisa, starts_at: t("2027-01-05 10:00"))
                 }.message
    assert_equal "SUMMER10 is for lessons from Mon 4 Jan until Sun 31 Jan.", refusal(starts_at: t("2027-01-03 10:00"))
    assert_equal "SUMMER10 is for lessons from Mon 4 Jan until Sun 31 Jan.", refusal(starts_at: t("2027-02-01 10:00"))
    assert_equal "SUMMER10 is for lessons that start from 9:00 am until 5:00 pm.", refusal(starts_at: t("2027-01-05 08:30"))
    assert_equal "SUMMER10 is for lessons that start from 9:00 am until 5:00 pm.", refusal(starts_at: t("2027-01-05 17:30"))
  end

  test "a code works once for each login, up to its total limit, and a use given back frees it" do
    code = make(max_uses: "2")
    use = code.uses.create!(user: lisa)
    assert_equal "You've already used SUMMER10.", refusal
    assert_raises(ActiveRecord::RecordNotUnique) { code.uses.create!(user: lisa) }

    code.uses.create!(user: users(:marcus))
    assert_equal "SUMMER10 has been used as many times as it allows.", refusal(payer: users(:alex))

    use.update!(given_back_at: Time.current)
    assert_equal code, find
    assert code.uses.create!(user: lisa), "a use given back frees the code for that login"
  end

  test "two students book with a code's last use, both told it works: the second to be counted is refused" do
    code = make(max_uses: "1")
    first, second = [ [ "10:00", "11:00" ], [ "12:00", "13:00" ] ].map do |from, to|
      create_confirmed(learner: :marcus, starts_at: t("2026-12-16 #{from}"), ends_at: t("2026-12-16 #{to}"))
    end
    PromoCodes::Uses.count!(code, payer: users(:marcus), on: first)
    error = assert_raises(PromoCodes::Refused) { PromoCodes::Uses.count!(code, payer: users(:alex), on: second) }
    assert_equal [ "SUMMER10 has been used as many times as it allows.", 1, nil ], [ error.message, code.uses.count, second.reload.promo_code ]
  end

  test "a coach's code for new students refuses someone already on the coach's Students list" do
    PromoCode.create!(code: "WELCOME", coach_profile: daniel, percent_off: 20, new_students_only: true)
    assert find("welcome")
    CoachStudent.join!(daniel, payer: lisa, learner: Learner.create!(name: "Chloe"), on: Date.new(2026, 12, 1))
    assert_equal "WELCOME is for students new to this coach.", refusal("welcome")
    assert find("welcome", payer: users(:marcus))
    PromoCode.create!(code: "ANYONE", coach_profile: daniel, percent_off: 20)
    assert find("anyone"), "a code without the box works for someone already on the Students list"
  end

  test "a price that isn't whole cents, 0 or more, is a mistake in the code and raises" do
    [ -1, 85.5, nil ].each { |price| assert_raises(ArgumentError) { PromoCodes::Price.off_cents(PromoCode.new(percent_off: 10), price) } }
  end

  test "a percentage's part of a cent is dropped, and an amount takes off no more than the price" do
    third = PromoCode.new(percent_off: 33)
    assert_equal [ 2821, 5729 ], [ PromoCodes::Price.off_cents(third, 8550), PromoCodes::Price.after_cents(third, 8550) ]
    assert_equal 0, PromoCodes::Price.after_cents(PromoCode.new(percent_off: 100, coach_profile: daniel), 8550)
    # One of HiCoach's takes at most S$80, unless what was booked keeps no limit.
    hicoach = PromoCode.new(percent_off: 100)
    assert_equal [ 550, 0 ], [ PromoCodes::Price.after_cents(hicoach, 8550), PromoCodes::Price.after_cents(hicoach, 8550, most: nil) ]
    ten = PromoCode.new(amount_off_cents: 1000)
    assert_equal [ 7000, 0 ], [ PromoCodes::Price.after_cents(ten, 8000), PromoCodes::Price.after_cents(ten, 500) ]
    assert_equal 500, PromoCodes::Price.off_cents(ten, 500)
  end

  test "a HiCoach code is for lessons, not packages, and a coach's own code comes before HiCoach's" do
    hicoach = make
    assert_equal "SUMMER10 is for lessons, not packages.", refusal(package: true)

    own = PromoCode.create!(code: "SUMMER10", coach_profile: daniel, percent_off: 10, packages: true)
    assert_equal own, find
    assert_equal own, find(package: true)
    assert_equal hicoach, find(coach: mei)

    PromoCodes.stop!(own)
    assert_equal hicoach, find, "the coach's own has ended, so HiCoach's is the one found"
    PromoCodes.stop!(hicoach)
    assert_equal "SUMMER10 has ended.", refusal
  end
end
