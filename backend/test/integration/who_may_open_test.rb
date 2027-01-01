require "test_helper"
require_relative "admin/admin_test_helper"

# Who may open each address, read from the routes, so a new address is checked without being added here: it needs a
# sign-in, the right side, or the record to be one's own, or it is named below as open. What another account finds by
# an id in the app's API is another_accounts_ids_test's; what a coach's or HiCoach's own page shows is its own test's.
class WhoMayOpenTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  # The app's API before anyone is signed in: signing in, a new password, and which builds are too old.
  OPEN_API = [ "GET /api/v1/app_version", "POST /api/v1/sessions", "POST /api/v1/sessions/google", "POST /api/v1/sessions/apple",
               "POST /api/v1/sessions/apple/callback", "POST /api/v1/password_resets", "POST /api/v1/password_resets/finish",
               "POST /api/v1/sign_in_codes", "POST /api/v1/sign_in_codes/finish" ].freeze
  # The admin panel's own sign-in and sign-out.
  OPEN_ADMIN = [ "GET /admin/sign_in", "POST /admin/sign_in/google", "POST /admin/sign_in/rehearsal", "DELETE /admin/sign_in" ].freeze
  # hicoach.app's addresses that name no one's record by its id: a link whose code is the key to it, an unsubscribe
  # link, and a coach's public page, chat or review, by the coach's name in the address.
  NOT_BY_ID = %r{\A/(l|p|g|parent)/:code|\A/emails/stop/:token|\A/(chat/|home/reviews/)?:slug}
  # Stands in for every id where nobody gets as far as looking for the record.
  NOBODYS = Hash.new("00000000-0000-4000-8000-000000000000").freeze

  test "the app's API answers nobody without a sign-in, nor one that has been switched off, but where it is named here" do
    travel_to(t("2026-12-12 08:45")) do
      # A sign-in on hicoach.app is no sign-in to the API: the browser's cookie is sent with each of these.
      browser_sign_in(users(:lisa))
      assert_equal [], OPEN_API - routes("/api/v1/").map(&:first)
      old = auth(:daniel)
      users(:daniel).update_columns(switched_off_at: Time.current)

      closed = routes("/api/v1/").reject { |name, _| OPEN_API.include?(name) }
      closed.each do |name, verb, spec|
        [ {}, old ].each do |headers|
          send(verb, fill(spec), headers: headers, as: (:json unless verb == :get))
          assert_response :unauthorized, "#{name} #{headers.empty? ? 'without a sign-in' : 'with a switched-off account'}"
        end
      end
      assert_operator closed.size, :>, 150
    end
  end

  test "the coach side of the API is closed to a student" do
    travel_to(t("2026-12-12 08:45")) do
      headers = auth(:lisa)
      coach = routes("/api/v1/coach/").reject { |name, _| name.end_with?("/coach/profile") }
      coach.each do |name, verb, spec|
        send(verb, fill(spec), headers: headers, as: (:json unless verb == :get))
        assert_response :forbidden, name
      end
      assert_operator coach.size, :>, 80
    end
  end

  test "the admin panel sends everyone but staff to its sign-in, whichever address and button" do
    travel_to(t("2026-12-12 08:45")) do
      browser_sign_in(users(:daniel))
      closed = routes("/admin").reject { |name, _| OPEN_ADMIN.include?(name) }
      closed.each do |name, verb, spec|
        send(verb, fill(spec))
        assert_redirected_to "/admin/sign_in", name
      end
      assert_operator closed.size, :>, 60
    end
  end

  test "a parent another parent removed finds nothing of the child's on hicoach.app, by any id, and changes nothing" do
    with_payments do
      travel_to(t("2026-12-12 08:45")) do
        theirs = chloes_records
        records = theirs.values.uniq
        pages = web_pages_by_id
        before = records.map { _1.reload.attributes }

        # Signed out, each goes to the sign-in or shows it, and says nothing of whose it is.
        pages.each do |name, verb, spec|
          send(verb, fill(spec, theirs))
          assert_includes (verb == :get ? [ 200, 302, 303 ] : [ 302, 303, 403 ]), response.status, "#{name}, signed out"
          assert_no_match(/Chloe|Lisa|Daniel/, response.body, "#{name}, signed out")
        end

        browser_sign_in(removed_parent)
        pages.each do |name, verb, spec|
          send(verb, fill(spec, theirs))
          # Removing leads to their own list, the same for a child or holiday that never was: one that is gone may be
          # their own second press.
          removing = verb == :post && spec.match(%r{\A(/account/(?:children|holidays))/:id/remove\z})
          removing ? assert_redirected_to(removing[1], name) : assert_response(:not_found, name)
        end
        assert_equal before, records.map { _1.reload.attributes }
        assert_operator pages.size, :>, 40

        # Lisa, whose they are, finds each: a "not found" above is about whose it is.
        delete "/auth"
        browser_sign_in(users(:lisa))
        pages.select { |_, verb, _| verb == :get }.each do |name, verb, spec|
          send(verb, fill(spec, theirs))
          assert_not_equal 404, response.status, "#{name}, as Lisa"
        end
      end
    end
  end

  test "a form of a link, a class or the account, sent signed out, goes back to its page and changes nothing" do
    travel_to(t("2026-12-12 08:45")) do
      week = chloes_records.fetch("classes").group_class
      link = LessonLink.create!(coach_profile: coach_profiles(:daniel), lesson: lessons(:chloe_dec_19), for_child: false, place_chosen_by: "coach")
      forms = %w[join leave wait wait_way stop_waiting].map { "/g/#{week.shared_code}/#{_1}" } + %w[place confirm decline].map { "/l/#{link.display_code}/#{_1}" }
      forms.each do |form|
        post form, params: { learner_id: learners(:chloe).id, way: "tell", scope: "this_class" }
        assert_redirected_to form[%r{\A/./[^/]+}], form
        assert_empty flash.to_h.keys.grep(/error/), "#{form}: they sign in there first"
      end
      { "name" => { name: "Nobody", change: "1" }, "parent" => { code: "12345678", name: "May Moh" }, "parent/code" => { email: "may.moh@example.sg" } }.each do |form, sent|
        post "/account/#{form}", params: sent
        assert_response :redirect, form
      end
      assert_equal [ 0, "confirmed" ], [ GroupClassWait.count, week.places.sole.status ]
    end
  end

  test "Rails' own upload and file addresses, which HiCoach has no use for, are not there" do
    post "/rails/active_storage/direct_uploads", params: { blob: { filename: "a.png", byte_size: 1, checksum: "x", content_type: "image/png" } }, as: :json
    assert_response :not_found
  end

  test "another website can't show a page of ours inside its own" do
    travel_to(t("2026-12-12 08:45")) do
      browser_sign_in(users(:lisa))
      [ "/home", "/account/card", "/daniel-reyes", "/admin/sign_in" ].each do |path|
        get path
        assert_equal "SAMEORIGIN", response.headers["X-Frame-Options"], path
      end
      sign_in_staff
      get "/admin/chats"
      assert_equal "SAMEORIGIN", response.headers["X-Frame-Options"]
    end
  end

  private

  def browser_sign_in(user)
    post "/auth/password", params: { email: user.email, password: "correct-horse", return_to: "/home" }
    assert_redirected_to "/home"
  end

  # ["GET /admin/fees", :get, "/admin/fees"] for each route under the path.
  def routes(under)
    Rails.application.routes.routes.filter_map do |route|
      spec = route.path.spec.to_s.delete_suffix("(.:format)")
      [ "#{route.verb} #{spec}", route.verb.downcase.to_sym, spec ] if spec.start_with?(under) && route.verb.present?
    end
  end

  def web_pages_by_id
    routes("/").select { |_, _, spec| spec.include?(":") && !spec.match?(%r{\A/(api|admin|rails)/}) && !spec.match?(NOT_BY_ID) }
  end

  # The address with a record in the place of each id, known by the id's own name or by what stands before it.
  def fill(spec, records = NOBODYS)
    parts = spec.split("/")
    parts.each_with_index.map do |part, i|
      next part unless part.start_with?(":")
      next(parts[i - 1] == "payments" ? "lessons" : "photo") if part == ":kind"

      # A file of a lesson's disagreement isn't one of a class place's.
      before = part == ":file_id" && parts.include?("classes") ? "class files" : parts[i - 1]
      record = records[part] || records[before]
      flunk "#{spec} names a kind of record this test has none of: add one in chloes_records." unless record
      record.is_a?(String) ? record : record.id
    end.join("/")
  end

  # Tom joined as Chloe's parent and was removed again. He pays for nothing.
  def removed_parent
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse", whatsapp_number: "+6591239999")
    ParentLinks.accept(ParentLinks.create(users(:lisa), learners(:chloe), now: Time.current), tom, now: Time.current)
    ParentLinks.remove(users(:lisa), learners(:chloe), tom.id)
    tom
  end

  # What stands before an id in hicoach.app's addresses, and one of Chloe's, whom Lisa pays for.
  def chloes_records
    lisa = users(:lisa)
    chloe = learners(:chloe)
    coach = coach_profiles(:daniel)
    lesson = lessons(:chloe_dec_19)
    give_card(lisa)
    rates = (1..4).to_h { [ _1.to_s, 3600 ] }
    weekly = GroupClassSeries.create!(coach_profile: coach, sport: sports(:tennis), title: "Juniors", weekday: 3, start_minute: 480,
                                      duration_minutes: 60, capacity: 4, status: "active", location_name: "Kallang",
                                      starts_on: "2026-12-16", rates: rates)
    group_class = GroupClass.create!(group_class_series: weekly, coach_profile: coach, sport: sports(:tennis), title: "Juniors",
                                     starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"), capacity: 4, status: "open",
                                     location_name: "Kallang", rates: rates)
    place = group_class.places.create!(learner: chloe, payer: lisa, status: "confirmed")
    disagreement = Disagreement.create!(lesson: lesson, side: "student", opened_by: lisa, opened_at: Time.current, reason: "It rained.")
    about_place = Disagreement.create!(group_class_place: place, side: "student", opened_by: lisa, opened_at: Time.current, reason: "Nobody came.")
    move = RescheduleRequest.create!(lesson: lesson, requested_by: coach.user, scope: "this_lesson", status: "waiting",
                                     new_starts_at: t("2026-12-20 11:00"), new_ends_at: t("2026-12-20 12:00"))
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 72_000)
    { "lessons" => lesson, "pay" => lesson, "classes" => place, "class" => place,
      "requests" => recurring_series(:chloe_saturdays), ":request_id" => move, "weeks" => series_weeks(:chloe_dec_26_holiday),
      "children" => chloe, "parents" => lisa,
      "month" => give_month(weekly, learner: chloe, payer: lisa, now: Time.current, status: "starting"),
      "files" => DisagreementFile.create!(lesson: lesson, disagreement: disagreement, attached_at: Time.current, uploaded_by: lisa, side: "student",
                                          key: "disagreements/x.pdf", name: "x.pdf", content_type: "application/pdf"),
      "class files" => DisagreementFile.create!(group_class_place: place, disagreement: about_place, attached_at: Time.current, uploaded_by: lisa, side: "student",
                                                key: "disagreements/y.pdf", name: "y.pdf", content_type: "application/pdf"),
      "holidays" => StudentHoliday.create!(learner: chloe, set_by: lisa, starts_on: "2027-02-01", ends_on: "2027-02-02"),
      "packages" => PackagePurchase.create!(package: package, coach_profile: coach, sport: sports(:tennis), payer: lisa, hours: 10,
                                            price_cents: 72_000, payout: package.payout, expiry_weeks: 52, status: "paid") }
  end
end
