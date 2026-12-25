require "test_helper"
require_relative "story_helper"
require_relative "../admin/admin_test_helper"

# Six weeks of one family's money, from the side of the parent who pays: Lisa pays for Chloe's lessons with Daniel (S$80
# an hour) and Adam's with Mei (S$60 an hour). After every step each place that has an amount is read and compared to the
# cent: History and every lesson's page, "Your packages", "Your card" (the app and hicoach.app both), her notices and
# emails, and what HiCoach's staff read of her: the lists of lessons and payments, her credit, what she owes and what she
# spent this year. What came off her card, less what went back, is also asked of the bank (Payments::Fake).
#
# Worked out by hand from docs/requirements.md:
#
#   2026                                                                       taken    in all     credit after
#   15 Dec  Chloe, 1 h by card                                                  80.00    80.00
#   15 Dec  HiCoach gives half of it back                                      -40.00    40.00
#   17 Dec  Adam, 1 h 30 min: the hold is lost and the card declined, then paid 90.00   130.00
#   20 Dec  Adam's lesson of 21 Dec, cancelled 22 hours before                  60.00   190.00
#   22 Dec  5 hours with Daniel, S$375 less 10% (S$37.50)                      337.50   527.50     Daniel 5 h
#   23 Dec  Chloe, 1 h with credit                                               0.00   527.50     Daniel 4 h
#   28 Dec  Adam, 1 h, cancelled for rain: charged, and the hour is credit      60.00   587.50     Mei 1 h
#   2027, where "spent this year" starts again
#    5 Jan  Chloe's weekly class: S$60 held, three came, S$45 each              45.00    45.00
#    6 Jan  Adam, 1 h 30 min on 8 Jan: 1 h of credit, S$30 the bank took early  30.00    75.00     Mei 0
#   10 Jan  Adam, 1 h on 15 Jan: the bank took S$60 early                       60.00   135.00
#   11 Jan  that lesson, cancelled in time: the money is credit                  0.00   135.00     Mei 1 h
#   12 Jan  the class: two came, S$60 each                                      60.00   195.00
#   13 Jan  the last hours with Daniel are booked: the package renews, S$375   375.00   570.00     Daniel 5 h
#   13 Jan  Chloe leaves the class in time: S$60 was held for 19 Jan, let go     0.00   570.00
#   18 Jan  5 hours with Mei by PayNow                                         275.00   845.00     Mei 6 h
#   20 Jan  Adam, 1 h 30 min with credit                                         0.00   845.00     Mei 4 h 30 min
#   22 Jan  her bank takes back the S$30 of 8 Jan                              -30.00   815.00
#   23 Jan  HiCoach wins that dispute, so the bank gives it back                 30.00   845.00
#   24 Jan  her bank takes back the renewal, none of it used: she owes nothing -375.00   470.00     Daniel 0
class FamilyMoneyStoryTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include AdminTestHelper
  include StoryHelper

  TAKEN = [ "Taken", "Taken before the lesson", "Taken before the lesson, and became credit" ].freeze

  def lisa = users(:lisa)
  def daniel = coach_profiles(:daniel)
  def mei = coach_profiles(:mei)

  # Both coaches free all day, with nothing booked, and Lisa's two children.
  setup do
    travel_to t("2026-12-12 08:45")
    ActiveRecord::Base.connection.disable_referential_integrity { [ Lesson, RecurringSeries, SeriesWeek, CoachHoliday, CalendarBusyBlock ].each(&:delete_all) }
    WeeklyAvailability.delete_all
    { daniel => 8000, mei => 6000 }.each do |coach, cents|
      (1..7).each { WeeklyAvailability.create!(coach_profile: coach, weekday: _1, start_minute: 420, end_minute: 1260) }
      CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: cents)
    end
    @chloe = learners(:chloe)
    @adam = Learner.create!(name: "Adam", birth_year: 2015)
    { @chloe => daniel, @adam => mei }.each do |child, coach|
      GuardianLink.find_or_create_by!(parent: lisa, learner: child)
      CoachStudent.find_or_create_by!(coach_profile: coach, payer: lisa, learner: child) { _1.joined_on = Date.new(2026, 9, 1) }
    end
    [ lisa, users(:sarah_koh), users(:marcus) ].each { give_card(_1) }
    @lessons = {}
    @costs = {}
    @credit = {}
    @why_none = {}
    @packages = Hash.new(0)
    @disputed = {}
    @read = []
  end

  test "Lisa, HiCoach's staff and the bank read the same money all the way" do
    with_paynow do |bank|
      @bank = bank

      # One lesson by card.
      book :chloe_1, daniel, @chloe, "2026-12-15 10:00", 60, at: "2026-12-12 08:45", held: "S$80"
      everyone_reads spent: 0, held: 8000
      after_lesson "2026-12-15 11:06"
      @costs[:chloe_1] = [ "S$80", "S$80 charged to your card", "S$80 charged" ]
      everyone_reads spent: 8000

      # Half of it goes back to the card.
      staff = sign_in_approver
      reset!
      report = Disagreements::Write.new(lesson(:chloe_1), user: lisa, side: "student", text: "It started late.", now: Time.current).call
      travel_to t("2026-12-15 14:00")
      perform_enqueued_jobs { Disagreements::Decide.new(report, choice: "refunded-30", decision: "Half.", by: staff, now: Time.current).call }
      told "S$40 goes back to your card."
      jobs
      @costs[:chloe_1] = [ "S$80, S$40 going back", "S$80 charged to your card, S$40 is going back", "S$80 charged, S$40 being sent back" ]
      everyone_reads spent: 4000
      @bank.refund_becomes(@bank.refunds.keys.sole, "ACCEPTED")
      travel_to t("2026-12-16 09:00")
      jobs
      @costs[:chloe_1] = [ "S$80, S$40 back", "S$80 charged to your card, S$40 went back", "S$80 charged, S$40 given back" ]
      everyone_reads spent: 4000
      web_sign_in(:lisa, to: "/home/lessons/#{@lessons[:chloe_1]}")
      get "/home/lessons/#{@lessons[:chloe_1]}"
      sees "S$40 went back to your card. The bank can take some days to show it."
      doesnt_see "goes back"

      # The hold is lost during the lesson and the card is declined at its end; then she pays.
      book :adam_1, mei, @adam, "2026-12-17 16:00", 90, at: "2026-12-16 15:00", held: "S$90"
      travel_to t("2026-12-17 17:00")
      @bank.intent_becomes(lesson(:adam_1).card_payments.sole.intent_id, "CANCELLED")
      @bank.decline_with = "insufficient_funds"
      after_lesson "2026-12-17 17:36"
      told "S$90 for Adam's lesson with Mei on Thu 17 Dec, 4:00 pm isn't paid for yet.", email: true
      @costs[:adam_1] = [ "S$90 to pay", "S$90 not paid yet", "S$90 owed" ]
      everyone_reads spent: 4000, owed: "S$90 for Adam's lesson on Thu 17 Dec, 4:00 pm isn't paid: your card was declined."
      @bank.decline_with = nil
      travel_to t("2026-12-17 20:00")
      on_the_web("/account/card") { post "/account/card/pay", params: { shown_cents: 9000 } }
      sees "S$90 paid. Thank you."
      @costs[:adam_1] = [ "S$90", "S$90 charged to your card", "S$90 charged" ]
      everyone_reads spent: 13_000

      # Cancelled late.
      book :adam_2, mei, @adam, "2026-12-21 16:00", 60, at: "2026-12-18 09:00", held: "S$60"
      travel_to t("2026-12-20 18:00")
      cancel :adam_2, "It's less than 24 hours before the lesson, so you pay S$60 and get no credit."
      @costs[:adam_2] = [ "Cancelled, not charged yet", "Not charged yet", "S$60 held" ]
      everyone_reads spent: 13_000, held: 6000
      after_lesson "2026-12-20 18:06"
      @costs[:adam_2] = [ "Cancelled, S$60", "S$60 charged to your card", "S$60 charged" ]
      everyone_reads spent: 19_000

      # A package, with 10% off.
      travel_to t("2026-12-22 09:00")
      PromoCode.create!(code: "FAMILY10", coach_profile: daniel, percent_off: 10, packages: true)
      page = package_page(daniel, 37_500)
      on_the_web(page) { post "#{page}/buy", params: { promo_code: "FAMILY10", auto_renew: "1", shown_cents: 33_750 } }
      sees "You now have 5 h of tennis credit", "Price S$337.50 (S$37.50 off with FAMILY10)"
      @packages[2026] += 33_750
      @credit["Daniel Reyes"] = "5 h"
      everyone_reads spent: 52_750

      # An hour of it.
      book :chloe_2, daniel, @chloe, "2026-12-23 10:00", 60, at: "2026-12-22 09:30"
      @credit["Daniel Reyes"] = "4 h"
      everyone_reads spent: 52_750
      after_lesson "2026-12-23 11:06"
      @costs[:chloe_2] = [ "1 credit used, 4 left", "1 credit used, 4 left", "1 h of credit" ]
      everyone_reads spent: 52_750

      # Rain.
      book :adam_3, mei, @adam, "2026-12-28 16:00", 60, at: "2026-12-26 09:00", held: "S$60"
      travel_to t("2026-12-28 15:00")
      reset!
      perform_enqueued_jobs { post "/api/v1/coach/lessons/#{@lessons[:adam_3]}/cancellation", params: { reason: "weather" }, headers: auth(:other_coach), as: :json }
      assert_response :ok
      told "for the weather. S$60 is charged to your card. 1 credit refunded, 1 left", email: true
      @credit["Mei Tan"] = "1 h"
      @costs[:adam_3] = [ "Cancelled, not charged yet. 1 credit refunded, 1 left", "Not charged yet, 1 credit refunded, 1 left", "S$60 held, 1 h of credit given back" ]
      everyone_reads spent: 52_750, held: 6000
      after_lesson "2026-12-28 15:06"
      @costs[:adam_3] = [ "Cancelled, S$60. 1 credit refunded, 1 left", "S$60 charged to your card, 1 credit refunded, 1 left", "S$60 charged, 1 h of credit given back" ]
      everyone_reads spent: 58_750

      # A weekly class, held six days before each week.
      travel_to t("2026-12-29 09:00")
      weekly = weekly_class
      on_the_web(weekly) { post "#{weekly}/join", params: { child_names: [ "Chloe" ] } }
      sees "Chloe is in Juniors every Tuesday, 8:00 am."
      %i[sarah_koh marcus].each { GroupClasses::Join.new(@class, users(_1), now: Time.current, myself: true).call }
      everyone_reads spent: 58_750
      travel_to t("2026-12-30 09:00")
      jobs
      everyone_reads spent: 58_750, held: 6000
      after_lesson "2027-01-05 09:06"
      @costs["Tue 5 Jan, 8:00 am"] = [ "S$45", "Chloe: S$45 charged to your card." ]
      everyone_reads spent: 4500

      # The bank takes the money early, and the lesson goes ahead.
      book :adam_4, mei, @adam, "2027-01-08 16:00", 90, at: "2027-01-06 09:00", held: "S$30"
      taken_early :adam_4
      @credit.delete("Mei Tan")
      reads_on :adam_4, "S$30 was already taken from your card. It pays for this lesson, and nothing more is taken."
      everyone_reads spent: 7500, ahead: 3000
      after_lesson "2027-01-08 17:36"
      @costs[:adam_4] = [ "1 credit used, 0 left, S$30", "1 credit used, 0 left, S$30 charged to your card", "1 h of credit, S$30 charged" ]
      everyone_reads spent: 7500, held: 6000

      # Again, and this lesson is cancelled in time. Sarah gives up her place in Tuesday's class, also in time.
      book :adam_5, mei, @adam, "2027-01-15 16:00", 60, at: "2027-01-10 09:00", held: "S$60"
      taken_early :adam_5
      GroupClasses::Leave.new(@class.group_class_series.group_classes.order(:starts_at).second, users(:sarah_koh),
                              learner_id: learners(:sarah_koh).id, scope: "this_class", now: Time.current).call
      everyone_reads spent: 13_500, ahead: 6000, held: 6000
      travel_to t("2027-01-11 09:00")
      cancel :adam_5, "The S$60 already taken from the card comes back as 1 h of credit."
      reads_on :adam_5, "The S$60 already taken from your card came back as 1 h of credit"
      @credit["Mei Tan"] = "1 h"
      everyone_reads spent: 13_500, ahead: 6000, held: 6000

      # A dearer week of the class, with Sarah away.
      after_lesson "2027-01-12 09:06"
      @costs["Tue 12 Jan, 8:00 am"] = [ "S$60", "Chloe: S$60 charged to your card." ]
      everyone_reads spent: 19_500, ahead: 6000

      # The last hours with Daniel are booked, so the package renews at its full price.
      book :chloe_3, daniel, @chloe, "2027-01-14 10:00", 120, at: "2027-01-12 10:00"
      book :chloe_4, daniel, @chloe, "2027-01-16 10:00", 60, at: "2027-01-12 10:30"
      told "Your 5 hours of tennis with Daniel renews automatically for S$375 when its last hour is booked."
      @credit["Daniel Reyes"] = "1 h"
      everyone_reads spent: 19_500, ahead: 6000
      get "/api/v1/student/packages", headers: auth(:lisa)
      assert_includes response.body, "once that is booked, S$375 is taken from your card."
      book :chloe_5, daniel, @chloe, "2027-01-17 10:00", 60, at: "2027-01-13 13:00"
      told "renewed: S$375 was charged to your card. 5 h of credit is left to book with Daniel."
      @packages[2027] += 37_500
      @credit["Daniel Reyes"] = "5 h"
      jobs
      everyone_reads spent: 57_000, ahead: 6000, held: 6000

      # Chloe leaves the class in time: what was held is let go, not taken.
      on_the_web(weekly) { post "#{weekly}/leave", params: { learner_id: @chloe.id, scope: "every_week", class_id: @class.group_class_series.class_to_show(Time.current).id } }
      jobs
      everyone_reads spent: 57_000, ahead: 6000
      after_lesson "2027-01-17 11:06"
      @costs[:chloe_3] = [ "2 credits used, 5 left", "2 credits used, 5 left", "2 h of credit" ]
      @costs[:chloe_4] = @costs[:chloe_5] = [ "1 credit used, 5 left", "1 credit used, 5 left", "1 h of credit" ]
      @costs[:adam_5] = [ "Cancelled, S$60. 1 credit refunded, 1 left", "S$60 charged to your card, 1 credit refunded, 1 left", "S$60 charged, 1 h of credit given back" ]
      everyone_reads spent: 57_000

      # Mei's package, by PayNow.
      travel_to t("2027-01-18 09:00")
      page = package_page(mei, 27_500)
      web_sign_in(:lisa, to: page)
      post "#{page}/paynow", params: { auto_renew: "1", shown_cents: 27_500 }, as: :json
      intent = response.parsed_body.fetch("intent_id")
      pay_paynow(@bank, intent)
      perform_enqueued_jobs { post "#{page}/pay", params: { intent_id: intent }, as: :json }
      get page
      sees "You now have 6 h of tennis credit"
      @packages[2027] += 27_500
      @credit["Mei Tan"] = "6 h"
      everyone_reads spent: 84_500

      # A lesson from it, and from the hour the cancelled one left.
      book :adam_6, mei, @adam, "2027-01-20 16:00", 90, at: "2027-01-19 09:00"
      after_lesson "2027-01-20 17:36"
      @credit["Mei Tan"] = "4 h 30 min"
      @costs["Tue 19 Jan, 8:00 am"] = [ "Cancelled" ]
      @costs[:adam_6] = [ "1.5 credits used, 4.5 left", "1.5 credits used, 4.5 left", "1 h 30 min of credit" ]
      everyone_reads spent: 84_500

      # Lisa disputes the S$30 of 8 Jan with her bank, which takes it back until HiCoach wins.
      travel_to t("2027-01-22 10:00")
      disputed lesson(:adam_4).card_payments.sole, "REQUIRES_RESPONSE", 3000
      paid = @costs[:adam_4]
      @costs[:adam_4] = [ "#{paid[0]}, S$30 back", "#{paid[1]}, S$30 taken back by the bank", "#{paid[2]}, S$30 taken back by the bank" ]
      everyone_reads spent: 81_500
      travel_to t("2027-01-23 10:00")
      disputed lesson(:adam_4).card_payments.sole, "WON", 3000
      @costs[:adam_4] = paid
      everyone_reads spent: 84_500

      # And the renewal: its credit goes with the money.
      travel_to t("2027-01-24 10:00")
      renewed = PackagePurchase.where(payer: lisa, coach_profile: daniel).order(:paid_at).last
      disputed renewed, "REQUIRES_RESPONSE", 37_500
      @packages[2027] -= 37_500
      @credit.delete("Daniel Reyes")
      @why_none["Daniel Reyes"] = "Your 5 h of unused credit can't be booked: your bank took back the payment for the package."
      everyone_reads spent: 47_000
      disputed renewed, "LOST", 37_500
      everyone_reads spent: 47_000
    end
  end

  private

  def lesson(name) = Lesson.find(@lessons.fetch(name))

  def jobs = perform_enqueued_jobs { [ CardChargesJob, CardHoldsJob, ClassPaymentsJob, CardRefundsJob, CardRefundsJob ].each(&:perform_now) }

  def after_lesson(at)
    travel_to t(at)
    jobs
  end

  # Lisa does something on hicoach.app, and is shown what comes after it.
  def on_the_web(page, &act)
    web_sign_in(:lisa, to: page)
    perform_enqueued_jobs(&act)
    follow_redirect! while response.redirect?
  end

  # Lisa books on the coach's page, reads what is held while she waits (nil: credit pays), and the coach accepts.
  def book(name, coach, child, starts_at, minutes, at:, held: nil)
    travel_to t(at)
    on_the_web("/#{coach.slug}") do
      post "/#{coach.slug}/book", params: { length: minutes.to_s, times: [ t(starts_at).iso8601 ], learner_id: child.id }
    end
    sees "Booking sent"
    held ? sees("#{held} is held on your card, not taken.") : doesnt_see("held on your card")
    @lessons[name] = path[/\h{8}(-\h{4}){3}-\h{12}/]
    reset!
    perform_enqueued_jobs { post "/api/v1/coach/bookings/#{@lessons[name]}/accept", headers: auth(coach == daniel ? :daniel : :other_coach) }
    assert_response :ok
    booked = app_reads("lessons/#{@lessons[name]}")["lines"].join(" ")
    held ? assert_includes(booked, "#{held} is held on your card, not taken. It is charged when the lesson ends.") : assert_not_includes(booked, "held")
  end

  def cancel(name, cost)
    page = "/home/lessons/#{@lessons[name]}"
    web_sign_in(:lisa, to: page)
    get "#{page}/cancel"
    sees cost
    on_the_web(page) { post "#{page}/cancel", params: { scope: "this_lesson" } }
  end

  # Airwallex takes the money of a hold itself.
  def taken_early(name)
    payment = lesson(name).card_payments.sole
    @bank.capture(payment.intent_id, payment.amount_cents)
    perform_enqueued_jobs { Payments::Sync.new(payment, now: Time.current).call }
  end

  # Lisa's bank takes the money of a payment back, or gives it back once HiCoach wins.
  def disputed(paid, status, cents)
    @bank.dispute_becomes("dispute_#{paid.intent_id}", intent_id: paid.intent_id, stage: "CHARGEBACK", status: status, amount_cents: cents)
    perform_enqueued_jobs { Payments::Chargeback.new("dispute_#{paid.intent_id}", now: Time.current).call }
    status == "WON" ? @disputed.delete(paid.intent_id) : @disputed[paid.intent_id] = cents
  end

  def package_page(coach, cents)
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 5, price_cents: cents)
    URI(PackageLink.create!(coach_profile: coach, package: package).url).path
  end

  # Daniel's class every Tuesday at 8:00 am: S$60 each for two, S$45 each for three. Returns its page.
  def weekly_class
    form = { starts_at: "2027-01-05T08:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre", capacity: 3,
             min_students: 2, title: "Juniors", rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 4500 } ] }
    @class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(form), now: Time.current).call
    "/g/#{@class.group_class_series.display_code}"
  end

  # Something Lisa hadn't been told before says it: a notice, and an email with the same words.
  def told(words, email: false)
    new = notices_of(:lisa).map { _1["body"] } - @read
    assert new.any? { _1.include?(words) }, "No notice says: #{words}. New: #{new}"
    @read += new
    return unless email

    mail = ActionMailer::Base.deliveries.last
    assert_equal [ lisa.email ], mail.to
    assert_includes mail.text_part.body.to_s.squish, words
  end

  def app_reads(path)
    get "/api/v1/student/#{path}", headers: auth(:lisa)
    assert_response :ok, path
    response.parsed_body
  end

  def reads_on(name, words) = assert_includes(app_reads("lessons/#{@lessons[name]}")["lines"].join(" "), words)

  # Every place, now. spent: what came off her card and PayNow this year less what went back; held: on her card now;
  # owed: the line on "Your card"; ahead: taken for a lesson that isn't in History yet.
  def everyone_reads(spent:, held: 0, owed: nil, ahead: 0)
    year = Time.current.in_time_zone.year
    history = history_by_time
    assert_equal @costs.to_h { |name, (cost)| [ name.is_a?(Symbol) ? Copy.day_time(lesson(name).starts_at) : name, cost ] }, history.transform_values(&:last), "History"
    in_history = history.values.select { _1.first.end_with?(year.to_s) }.sum { |_, cost| cents_in(cost) }
    assert_equal spent, in_history + ahead + @packages[year], "History, packages and what was taken for lessons ahead"

    card = app_reads("card")
    assert_equal [ owed ].compact, card.dig("owed", "lines").to_a.map { _1["line"] }, "Your card"
    lines = app_reads("packages")["coaches"].to_h { [ _1["name"], _1["credit_lines"].first ] }.compact
    why, lines = lines.partition { |_, line| line.include?("your bank took back") }.map(&:to_h)
    assert_equal [ @credit, @why_none ], [ lines.transform_values { _1[/\A(.*?) of credit/, 1] }, why ], "Your packages"
    details = @costs.keys.grep(Symbol).to_h { |name| [ name, app_reads("lessons/#{@lessons[name]}")["rows"].find { _1["label"] == "Payment" }&.fetch("value") ] }
    assert_equal @costs.slice(*details.keys).transform_values(&:second), details, "each lesson's page"
    the_web_reads(history, lines, details, owed)
    staff_read(spent, held)
    the_bank_has(held)
  end

  # What each lesson cost in the app's History, by when it was: ["January", or "December 2026" in another year; the cost].
  def history_by_time
    app_reads("lessons/history")["months"].flat_map do |month|
      name = month["name"].match?(/\d/) ? month["name"] : "#{month['name']} #{Time.current.in_time_zone.year}"
      month["lessons"].map { [ _1["when"], [ name, _1["cost"] ] ] }
    end.to_h
  end

  # What a cost in History says was taken, less what went back or is going back: "S$80, S$40 back" is 4000.
  def cents_in(cost)
    return 0 if cost.end_with?("to pay")

    cost.scan(/S\$([\d,.]*\d)( going)?( back)?/).sum { |amount, _, back| (amount.delete(",").to_r * 100).to_i * (back ? -1 : 1) }
  end

  def the_web_reads(history, credit, details, owed)
    web_sign_in(:lisa, to: "/home")
    get "/home"
    sees(*credit.values)
    get "/home/history"
    class_pages = css_select("a[href^='/g/']").to_h { |row| [ row.text[/\w{3} \d+ \w{3}, \d+:\d\d [ap]m/], row["href"] ] }
    history.each { |at, (_, cost)| assert_match(/#{Regexp.escape(at)}.{0,60}#{Regexp.escape(cost)}/, page_text) }
    get "/account/card"
    owed ? sees(owed) : doesnt_see("isn't paid")
    details.each do |name, words|
      get "/home/lessons/#{@lessons[name]}"
      sees "Payment #{words}"
    end
    @costs.except(*details.keys).each do |at, (_, words)|
      next unless words # a place given up has no page of its own

      get class_pages.fetch(at)
      sees words
    end
  end

  def staff_read(spent, held)
    reset!
    sign_in_approver
    get "/admin/students/#{lisa.id}"
    assert_response :ok
    sees "Spent: #{Copy.money(spent)}."
    rows = css_select("#payments tbody tr").map { |row| row.css("td").map { _1.text.squish } }
    of_year = rows.select { _1.first.include?(Time.current.in_time_zone.year.to_s) }
    taken = of_year.select { |row| TAKEN.include?(row[3][/\A(.*?)(?: Refund of| S\$[\d.]+ disputed|\z)/, 1]) }
    back = of_year.sum { |row| row[3].scan(/Refund of S\$([\d.]+)/).sum { |(amount)| (amount.to_r * 100).to_i } }
    assert_equal spent, taken.sum { cents_in(_1[2]) } - back - @disputed.values.sum, "staff's list of payments"
    @disputed.each { |id, cents| assert_includes rows.find { _1.last == id }[3], "#{Copy.money(cents)} disputed with their bank" }
    assert_equal held, rows.select { _1[3] == "Held, not taken" }.sum { cents_in(_1[2]) }, "what staff read as held"
    past = css_select("#past tbody tr").to_h { |row| row.css("td").map { _1.text.squish }.values_at(0, -1) }
    assert_equal @costs.keys.grep(Symbol).to_h { |name| [ lesson(name).starts_at.in_time_zone.strftime("%a %-d %b %Y, %-I:%M %P"), @costs[name].third ] }, past, "staff's list of lessons"
    left = Admin::Students.credit_lines(Admin::Students::Page.new(lisa, now: Time.current).credit).to_h { _1.match(/\A(.*) of tennis with (.*), expires/).captures.reverse }
    assert_equal @credit, left, "staff's figures of her credit"
  end

  def the_bank_has(held)
    hers = CardPayment.where(payer: lisa).pluck(:intent_id) + PackagePurchase.where(payer: lisa).pluck(:intent_id)
    came = @bank.captured.select { hers.include?(_1.first) }.sum(&:last) - @bank.refunds.values.sum { _1[:amount_cents] } - @disputed.values.sum
    first_year = Time.current.in_time_zone.year == 2026
    assert_equal came, Admin::Students::Page.new(lisa, now: Time.current).spent_cents + (first_year ? 0 : 58_750), "the bank"
    assert_equal held, @bank.held.select { hers.include?(_1.first) }.sum(&:last), "held at the bank"
  end
end
