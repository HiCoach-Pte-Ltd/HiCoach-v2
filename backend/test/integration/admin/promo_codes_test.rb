require "test_helper"
require_relative "admin_test_helper"

# The admin panel's Promo codes page (slice 11, piece 11; spec, "Promo codes"): HiCoach's own codes.
class AdminPromoCodesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup { travel_to(t("2026-12-21 10:00")) }

  FIELDS = { code: "summer10", kind: "percent", value: "50", weekly: "first" }.freeze

  test "a payout approver makes a code, reads it in the list and stops it" do
    sam = sign_in_approver
    post "/admin/promo_codes", params: FIELDS.merge(coaches: "daniel-reyes", sport_ids: [ sports(:tennis).id ],
                                                    lessons_from: "2027-01-04", from_time: "09:00", to_time: "17:30",
                                                    max_uses: "100", ends_on: "2027-01-31")
    assert_redirected_to "/admin/promo_codes"
    assert_equal "SUMMER10 is saved.", flash[:notice]
    code = PromoCode.sole
    assert_equal sam, code.created_by
    code.uses.create!(user: users(:lisa))
    code.uses.create!(user: users(:marcus), given_back_at: Time.current) # the coach said no, so his doesn't count
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-22 10:00"), ends_at: t("2026-12-22 11:00"), promo_code: code)
    CoachEarning.create!(coach_profile: lesson.coach_profile, lesson: lesson, source: "promo_code", amount_cents: 3856, earned_at: Time.current)

    get "/admin/promo_codes"
    assert_response :ok
    assert_select "nav a.is-current", "Promo codes"
    assert_select "form[action='/admin/promo_codes'] input[name=code]"
    assert_select "th", "Paid to coaches"
    assert_select "details .admin-hint", text: /A code takes at most S\$80 off a lesson, and each lesson of a weekly one counts by itself/
    assert_select "tr", text: /SUMMER10.*50% off, at most S\$80.*The first lesson only.*Coaches: daniel-reyes.*Sports: Tennis.*Lessons from Mon 4 Jan 2027.*Starting from 9:00 am until 5:30 pm.*1 of 100.*S\$38\.56.*Sun 31 Jan 2027.*Can be used/m
    assert_select "tr button", "Stop"
    assert_equal "Stop SUMMER10? It stays on lessons already booked with it, and it can't be started again.",
                 css_select("form[action='/admin/promo_codes/#{code.id}']").sole["data-ask"]
    # A renewed package's credit paid half of the lesson after all, and half of HiCoach's part came off again.
    CoachEarning.create!(coach_profile: lesson.coach_profile, lesson: lesson, source: "promo_code_returned", amount_cents: -1928, earned_at: Time.current)
    get "/admin/promo_codes"
    assert_select "tr", text: /SUMMER10.*S\$19\.28/m

    # Its last day still has "Stop"; the day after there is nothing to stop.
    travel_to(t("2027-01-31 23:00")) { get "/admin/promo_codes" }
    assert_select "tr button", "Stop"
    travel_to(t("2027-02-01 00:30")) { get "/admin/promo_codes" }
    assert_select "tr", text: /SUMMER10.*Ended/m
    assert_select "tr button", count: 0

    delete "/admin/promo_codes/#{code.id}"
    assert_equal "SUMMER10 is stopped.", flash[:notice]
    get "/admin/promo_codes"
    assert_select "tr", text: /SUMMER10.*Stopped Mon 21 Dec 2026/m
    assert_select "tr button", count: 0
  end

  test "a longer list asks the database nothing more" do
    sign_in_approver
    add = lambda do |name|
      post "/admin/promo_codes", params: FIELDS.merge(code: name, coaches: "daniel-reyes", sport_ids: [ sports(:tennis).id ])
      assert_equal "#{name} is saved.", flash[:notice]
      get "/admin/promo_codes" # the notice is read
    end
    queries = lambda do
      count = 0
      ActiveSupport::Notifications.subscribed(->(*) { count += 1 }, "sql.active_record") { get "/admin/promo_codes" }
      count
    end
    add.call("SUMMER10")
    one = queries.call
    %w[SUMMER20 SUMMER30].each do |name|
      travel 1.minute
      add.call(name)
    end
    assert_equal one, queries.call
    assert_equal %w[SUMMER30 SUMMER20 SUMMER10], css_select("tbody td:first-child").map(&:text), "the newest first"
    assert_select "td", text: /Coaches: daniel-reyes.*Sports: Tennis/m, count: 3
  end

  test "a refused code says why and saves nothing" do
    sign_in_approver
    post "/admin/promo_codes", params: FIELDS.merge(value: "150")
    assert_equal "The percentage is a whole number from 1 to 100.", flash[:alert]
    post "/admin/promo_codes", params: FIELDS.merge(code: [ "A" ])
    assert_equal "A code is 4 to 20 letters and digits.", flash[:alert]
    post "/admin/promo_codes", params: FIELDS.merge(sport_ids: [ SecureRandom.uuid ])
    assert_equal "Pick the sports again.", flash[:alert]
    assert_equal 0, PromoCode.count
  end

  test "a refused code's form keeps every box, so no limit is forgotten" do
    sign_in_approver
    typed = { code: "summer10", kind: "amount", value: "10.50", weekly: "weeks", weeks: "4", coaches: "daniel-reys",
              lessons_from: "2027-01-04", lessons_to: "2027-01-30", from_time: "09:00", to_time: "17:30", max_uses: "100",
              ends_on: "2027-01-31" }
    post "/admin/promo_codes", params: typed.merge(sport_ids: [ sports(:tennis).id ])
    assert_response :unprocessable_entity
    typed.except(:kind, :weekly).each { |name, value| assert_select "input[name=#{name}][value='#{value}']" }
    assert_select "select[name=kind] option[selected][value=amount]"
    assert_select "select[name=weekly] option[selected][value=weeks]"
    assert_select "input[name='sport_ids[]'][checked]", 1
    assert_equal 0, PromoCode.count
  end

  test "staff who don't approve payouts read the list and can't make or stop a code" do
    code = PromoCode.create!(code: "WELCOME", amount_off_cents: 1000)
    sign_in_staff
    get "/admin/promo_codes"
    assert_response :ok
    assert_select "form[action='/admin/promo_codes']", count: 0
    assert_select "p", "Only staff named to approve payouts can make or stop a HiCoach code."
    assert_select "tr", text: /WELCOME.*S\$10 off.*Every lesson.*Every coach, sport, day and time.*0.*None.*Can be used/m
    assert_select "tr button", count: 0

    post "/admin/promo_codes", params: FIELDS
    assert_equal "Only staff named to approve payouts can make or stop a HiCoach code.", flash[:alert]
    delete "/admin/promo_codes/#{code.id}"
    assert_equal "Only staff named to approve payouts can make or stop a HiCoach code.", flash[:alert]
    assert_equal [ "WELCOME" ], PromoCode.pluck(:code)
    assert_nil code.reload.stopped_at
  end

  test "a coach's own code isn't on the page and can't be stopped from it" do
    own = PromoCode.create!(code: "DANIEL5", coach_profile: coach_profiles(:daniel), percent_off: 5)
    sign_in_approver
    get "/admin/promo_codes"
    assert_select ".admin-empty", "No codes yet."
    delete "/admin/promo_codes/#{own.id}"
    assert_response :not_found
    assert_nil own.reload.stopped_at
  end

  test "signed out, the page asks for sign-in" do
    code = PromoCode.create!(code: "WELCOME", amount_off_cents: 1000)
    get "/admin/promo_codes"
    assert_redirected_to "/admin/sign_in"
    post "/admin/promo_codes", params: FIELDS
    assert_redirected_to "/admin/sign_in"
    delete "/admin/promo_codes/#{code.id}"
    assert_redirected_to "/admin/sign_in"
    assert_equal [ "WELCOME" ], PromoCode.pluck(:code)
    assert_nil code.reload.stopped_at
  end
end
