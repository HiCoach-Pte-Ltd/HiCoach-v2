require "test_helper"

# Promo codes (spec, "Promo codes", the rules of 21 Dec 2026; slice 11, piece 11): HiCoach's codes as staff
# make them, and whether a typed code can be used (PromoCodes::Find).
class PromoCodesTest < ActiveSupport::TestCase
  setup { travel_to(t("2026-12-21 10:00")) }

  def daniel = coach_profiles(:daniel)
  def mei = coach_profiles(:mei)
  def tennis = sports(:tennis)
  def lisa = users(:lisa)

  def make(**fields)
    PromoCodes.create_hicoach!(staff: users(:priya), code: "summer 10", kind: "percent", value: "50", weekly: "first", **fields)
  end

  def find(typed = "SUMMER10", coach: daniel, payer: lisa, **rest)
    PromoCodes::Find.call(typed: typed, coach: coach, sport: tennis, payer: payer, **rest)
  end

  def refusal(...) = assert_raises(PromoCodes::Refused) { find(...) }.message

  test "a code is kept in capitals without spaces, and found however it is typed" do
    code = make
    assert_equal "SUMMER10", code.code
    assert_equal 50, code.percent_off
    assert_nil code.amount_off_cents
    assert_equal 1, code.weekly_lessons
    assert code.hicoach?
    assert_equal "50% off", code.discount_words
    assert_equal code, find(" Summer10 ")
    assert_equal code, find("summer 10", coach: mei)
  end

  test "a code is a percentage or an amount, never both" do
    amount = make(code: "TENOFF", kind: "amount", value: "10.50", weekly: "weeks", weeks: "4")
    assert_equal 1050, amount.amount_off_cents
    assert_nil amount.percent_off
    assert_equal 4, amount.weekly_lessons
    assert_equal "S$10.50 off", amount.discount_words
    assert_nil make(code: "ALWAYS", weekly: "every").weekly_lessons
    assert_raises(ActiveRecord::StatementInvalid) { amount.update_columns(percent_off: 10) }
  end

  test "what staff typed wrong is refused in words, and nothing is saved" do
    { { code: "abc" } => "A code is 4 to 20 letters and digits.",
      { code: "50%OFF" } => "A code is 4 to 20 letters and digits.",
      { value: "0" } => "The percentage is a whole number from 1 to 100.",
      { value: "101" } => "The percentage is a whole number from 1 to 100.",
      { kind: "amount", value: "ten" } => "The amount is in dollars, like 10 or 10.50.",
      { kind: "amount", value: "0" } => "The amount is in dollars, like 10 or 10.50.",
      { kind: "both" } => "Pick a percentage or an amount.",
      { weekly: "weeks", weeks: "0" } => "The number of weeks is from 1 to 52.",
      { weekly: nil } => "Pick which lessons of a weekly lesson get the discount.",
      { coaches: "daniel-reyes, nobody-here" } => "No coach has the booking page name nobody-here.",
      { lessons_from: "2027-02-01", lessons_to: "2027-01-01" } => "The last lesson day can't be before the first.",
      { from_time: "18:00", to_time: "09:00" } => "The latest start can't be before the earliest.",
      { max_uses: "0" } => "The total limit is a whole number, 1 or more."
    }.each do |fields, words|
      assert_equal words, assert_raises(Admin::Refused) { make(**fields) }.message
    end
    assert_equal 0, PromoCode.count

    make
    assert_equal "SUMMER10 is already a code.", assert_raises(Admin::Refused) { make(code: "Summer10") }.message
  end

  test "a code nobody made, a stopped code and one past its last day are refused" do
    assert_equal "NOPE isn't a code we know. Check the spelling.", refusal("nope")
    assert_equal "That isn't a code we know. Check the spelling.", refusal("  ")

    code = make(ends_on: "2026-12-24")
    assert_equal code, find(now: t("2026-12-24 23:59"))
    assert_equal "SUMMER10 has ended.", refusal(now: t("2026-12-25 00:00"))

    PromoCodes.stop!(code)
    assert_equal "SUMMER10 has ended.", refusal
    stopped_at = code.reload.stopped_at
    travel 1.hour
    PromoCodes.stop!(code)
    assert_equal stopped_at, code.reload.stopped_at
  end

  test "a code limited to some coaches, sports, lesson days or start times refuses the others" do
    golf = Sport.create!(name: "Golf")
    make(coaches: "Daniel-Reyes", sport_ids: [ tennis.id ], lessons_from: "2027-01-04", lessons_to: "2027-01-31",
         from_time: "09:00", to_time: "17:00")
    assert find(starts_at: t("2027-01-04 09:00"))
    assert find(starts_at: t("2027-01-31 17:00"))
    assert_equal "SUMMER10 can't be used with this coach.", refusal(coach: mei)
    assert_equal "SUMMER10 can't be used for golf.",
                 assert_raises(PromoCodes::Refused) { PromoCodes::Find.call(typed: "SUMMER10", coach: daniel, sport: golf, payer: lisa) }.message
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
  end

  test "a HiCoach code is for lessons, not packages, and a coach's own code comes before HiCoach's" do
    hicoach = make
    assert_equal "SUMMER10 is for lessons, not packages.", refusal(package: true)

    own = PromoCode.create!(code: "SUMMER10", coach_profile: daniel, percent_off: 10, packages: true)
    assert_equal own, find
    assert_equal own, find(package: true)
    assert_equal hicoach, find(coach: mei)
  end
end
