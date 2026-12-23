require "test_helper"

# Every address of the app's API that names a record by its id or code, called by a coach and by a student whose
# record it isn't: not found, and nothing is changed. The addresses are read from the routes, so a new one is
# checked without being added here; one that names a record of a new kind fails until setup has such a record.
class Api::V1::AnotherAccountsIdsTest < ActionDispatch::IntegrationTest
  # What anyone signed in may open: a coach's own pages, by the coach's public address, and a lesson link, whose
  # code is the key to it (who may answer one is lesson_link_accept_test's).
  OPEN = %r{/student/(coaches/:coach_slug|chats/:slug|lesson_links/:code)}
  # A coach's photo or video, named by which of the two it is, and a date of the coach's own hours.
  NOT_A_RECORD = %r{/coach/(media/:kind|weekly_hours/other_dates/:date)}

  setup do
    travel_to(t("2026-12-11 12:00"))
    coach = coach_profiles(:daniel)
    lisa = users(:lisa)
    chloe = learners(:chloe)
    tennis = sports(:tennis)
    lesson = lessons(:alex_sun)
    package = Package.create!(coach_profile: coach, sport: tennis, hours: 10, price_cents: 72_000)
    group_class = GroupClass.create!(coach_profile: coach, sport: tennis, title: "Beginners", starts_at: t("2026-12-16 08:00"),
                                     ends_at: t("2026-12-16 09:00"), capacity: 4, status: "open", location_name: "Kallang Tennis Centre")
    link = PackageLink.create!(coach_profile: coach, package: package, payer: lisa, learner: chloe)
    series = recurring_series(:ravi_mondays)
    file = DisagreementFile.create!(lesson: lesson, attached_at: Time.current, uploaded_by: users(:alex), side: "student",
                                    key: "disagreements/x.pdf", name: "x.pdf", content_type: "application/pdf")
    # What each part of an address before an id names, for the coach's side and the student's.
    both = { "lessons" => lesson, "bookings" => lessons(:james_wu_request), "group_classes" => group_class, "series" => series,
             "weekly_requests" => series, "reschedule_requests" => reschedule_requests(:alex_moves_sunday), "requests" => reschedule_requests(:alex_moves_sunday),
             "skipped_weeks" => series_weeks(:chloe_dec_26_holiday), "files" => file, "students" => chloe, "children" => chloe, "parents" => lisa,
             "conversations" => Conversation.create!(coach_profile: coach, person: lisa), "package_links" => link,
             "late_cancels" => (place = group_class.places.create!(learner: chloe, payer: lisa, status: "confirmed")), "no_show_reports" => place,
             "sports" => CoachSport.create!(coach_profile: coach, sport: tennis, hourly_rate_cents: 8000),
             "price_changes" => PriceChange.create!(coach_profile: coach, sport: tennis, applies_to: "all_series", rate_cents: 9000),
             "promo_codes" => coach.promo_codes.create!(code: "SUMMER", percent_off: 10),
             "reviews" => Review.create!(coach_profile: coach, author: lisa, stars: 5),
             "invited_students" => InvitedStudent.create!(coach_profile: coach, name: "Ana Lim", mobile: "+6591239777"),
             "rain_notices" => Notify.record(user: coach.user, kind: Rain::Notices::KIND, data: {}),
             "notifications" => Notify.record(user: lisa, kind: Notification::KINDS.last, data: {}),
             "student_holidays" => StudentHoliday.create!(learner: chloe, set_by: lisa, starts_on: "2027-02-01", ends_on: "2027-02-02") }
    @theirs = {
      "coach" => both.merge("holidays" => coach_holidays(:daniel_christmas), "packages" => package),
      "student" => both.merge("holidays" => both["student_holidays"], "packages" => PackagePurchase.create!(
        package: package, coach_profile: coach, sport: tennis, payer: lisa, hours: 10, price_cents: 72_000, payout: package.payout,
        expiry_weeks: 52, status: "paid"
      ))
    }
  end

  test "another coach and another student find nothing by someone else's id, and change nothing" do
    # Tom was Chloe's parent too, until Lisa removed him.
    tom = User.create!(name: "Tom Lee", email: "tom@example.sg", roles: [ "student" ], password: "correct-horse")
    ParentLinks.accept(ParentLinks.create(users(:lisa), learners(:chloe), now: Time.current), tom, now: Time.current)
    ParentLinks.remove(users(:lisa), learners(:chloe), tom.id)
    CoachProfile.create!(user: users(:daniel_two), slug: "daniel-reyes-2")
    signed_in = { "coach" => auth(:daniel_two), "student" => bearer(token_of("tom@example.sg")) }
    # Their own pages open, so a "not found" below is about the id.
    signed_in.each do |side, headers|
      get "/api/v1/#{side}/home", headers: headers
      assert_response :success
    end
    records = @theirs.values.flat_map(&:values).uniq
    before = records.map { _1.reload.attributes }

    checked = addresses.map do |verb, spec|
      side = spec.include?("/coach/") ? "coach" : "student"
      path = fill(spec, side)
      send(verb, path, headers: signed_in.fetch(side), params: ({} if verb == "get"), as: (:json unless verb == "get"))
      assert_response :not_found, "#{verb.upcase} #{spec}: #{response.body.first(200)}"
      spec
    end

    assert_operator checked.size, :>, 100
    assert_equal before, records.map { _1.reload.attributes }
  end

  private

  def token_of(email)
    post "/api/v1/sessions", params: { email: email, password: "correct-horse" }, as: :json
    response.parsed_body.fetch("token")
  end

  # [verb, address] for each route of the API with an id in it.
  def addresses
    Rails.application.routes.routes.filter_map do |route|
      spec = route.path.spec.to_s.delete_suffix("(.:format)")
      [ route.verb.downcase, spec ] if spec.start_with?("/api/v1/") && spec.include?(":") && !spec.match?(OPEN) && !spec.match?(NOT_A_RECORD)
    end
  end

  # The address with someone else's record in the place of each id.
  def fill(spec, side)
    parts = spec.split("/")
    parts.each_with_index.map do |part, i|
      next part unless part.start_with?(":")
      next "lessons" if part == ":kind"

      record = @theirs.fetch(side)[parts[i - 1] == ":kind" ? "lessons" : parts[i - 1]]
      flunk "#{spec} names a kind of record this test has none of: add one in setup." unless record
      part == ":code" ? record.code : record.id
    end.join("/")
  end
end
