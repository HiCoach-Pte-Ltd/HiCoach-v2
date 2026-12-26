require "test_helper"
require_relative "admin_test_helper"

# Students in the admin panel (spec, students piece, decided by Joshua on 9 Dec 2026): the list with
# its three views and search, and one student's page.
class AdminStudentsPagesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def lisa = users(:lisa)
  def daniel = coach_profiles(:daniel)

  # Lisa pays for Chloe's tennis with Daniel: 3 h of credit, a saved Visa, S$80 owed and a chat.
  def lisa_with_everything
    GuardianLink.create!(parent: lisa, learner: learners(:chloe))
    GuardianLink.create!(parent: users(:marcus), learner: learners(:chloe))
    CoachStudent.create!(coach_profile: daniel, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    CreditBatch.create!(payer: lisa, coach_profile: daniel, sport: sports(:tennis), source: "package", minutes: 180,
                        added_at: t("2026-11-01 10:00"), expires_on: Date.new(2027, 1, 31))
    give_card(lisa)
    owed = create_confirmed(learner: :chloe, payer: lisa, status: "completed",
                            starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    UnpaidCharge.create!(lesson: owed, payer: lisa, amount_cents: 8000, reason: "issuer_declined")
    Conversation.create!(coach_profile: daniel, person: lisa, last_message_at: t("2026-12-11 18:00"))
  end

  test "signed out, the pages ask to sign in" do
    get admin_students_path
    assert_redirected_to admin_sign_in_path
    get admin_student_path(lisa)
    assert_redirected_to admin_sign_in_path
  end

  test "the list shows students only, with their children, coaches, credit and what they owe" do
    lisa_with_everything
    staff = sign_in_staff
    travel_to(t("2026-12-12 12:00")) { get admin_students_path }
    assert_response :ok
    page = CGI.unescapeHTML(response.body)
    assert_includes page, admin_student_path(lisa)
    assert_includes page, "Chloe"
    assert_includes page, "3 h of tennis with Daniel Reyes, expires 31 Jan 2027"
    assert_includes page, "S$80"
    assert_not_includes page, admin_student_path(users(:daniel))
    assert_not_includes page, admin_student_path(staff)
  end

  test "someone taken off the staff list who is a student is in Students again, and their name leads to their page" do
    lisa_with_everything
    place = StaffMember.create!(email: "lisa@hicoach.app", user: lisa)
    sam = sign_in_staff
    chat = Conversation.find_by!(person: lisa)
    seen = lambda do
      travel_to(t("2026-12-12 12:00")) { get admin_students_path(view: "owes") }
      listed = css_select("a[href='#{admin_student_path(lisa)}']").any?
      get admin_chat_path(chat)
      linked = css_select("a[href='#{admin_student_path(lisa)}']").any?
      get admin_student_path(lisa)
      [ listed, linked, response.status ]
    end
    assert_equal [ false, false, 404 ], seen.call

    Admin::StaffList.new(by: sam).remove!(place)
    assert_equal [ true, true, 200 ], seen.call
  end

  test "a lesson cancelled for free isn't shown as paid with credit, and one cancelled late is" do
    lisa_with_everything
    travel_to(t("2026-12-12 12:00")) do
      %w[2026-12-16 2026-12-13].each do |day|
        lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("#{day} 09:00"), ends_at: t("#{day} 10:00"))
        assert_equal 60, lesson.reload.reserved_credit_minutes
        Lessons::CancelByStudent.new(lisa, lesson, scope: "this_lesson", now: Time.current).call
      end
    end
    sign_in_staff
    travel_to(t("2026-12-20 12:00")) { get admin_student_path(lisa) }
    paid = css_select("table.admin-table tr").to_h { |row| [ row.css("td").first&.text, row.css("td")[5]&.text ] }
    assert_equal "", paid.find { |day, _| day.to_s.include?("16 Dec") }.last
    assert_equal "1 h of credit", paid.find { |day, _| day.to_s.include?("13 Dec") }.last
  end

  test "a lesson from the old app says whether it was paid there, as its own page does" do
    { "2026-12-08" => true, "2026-12-09" => false, "2026-12-10" => nil }.each do |day, paid|
      create_confirmed(learner: :chloe, payer: lisa, paid_in_old_app: paid, starts_at: t("#{day} 09:00"), ends_at: t("#{day} 10:00"))
    end
    sign_in_staff
    travel_to(t("2026-12-12 12:00")) { get admin_student_path(lisa) }
    paid = css_select("#past tbody tr").map { |row| row.css("td").to_a.values_at(0, 5).map(&:text) }
    [ [ "Tue 8 Dec", "Paid in the old app" ], [ "Wed 9 Dec", "Not paid in the old app" ], [ "Thu 10 Dec", "" ] ].each do |day, words|
      assert_equal words, paid.find { _1.first.include?(day) }.last
    end
  end

  test "With unused credit lists only students whose credit can still be booked with" do
    travel_to(t("2026-12-12 12:00")) do
      give_credit(lisa, 60, expires_on: Date.new(2026, 12, 12)) # its last day
      give_credit(users(:priya), 60, expires_on: Date.new(2026, 12, 11))
      give_credit(users(:sarah_koh), 60, paid_back_minutes: 60)
      give_credit(users(:marcus), 60)
      booked = create_confirmed(learner: :chloe, payer: users(:marcus), starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 11:00"))
      assert_equal 60, booked.reload.reserved_credit_minutes

      sign_in_staff
      get admin_students_path(view: "credit")
      assert_equal [ admin_student_path(lisa) ], css_select("a.admin-row-link").map { _1["href"] }

      Lessons::CancelByStudent.new(users(:marcus), booked, scope: "this_lesson", now: Time.current).call
      get admin_students_path(view: "credit")
      assert_equal [ lisa, users(:marcus) ].map { admin_student_path(_1) }.sort, css_select("a.admin-row-link").map { _1["href"] }.sort
    end
  end

  test "the views and the search narrow the list" do
    lisa_with_everything
    sign_in_staff
    travel_to(t("2026-12-12 12:00")) do
      get admin_students_path(view: "credit")
      assert_includes response.body, admin_student_path(lisa)
      assert_not_includes response.body, admin_student_path(users(:priya))

      get admin_students_path(view: "owes")
      assert_includes response.body, admin_student_path(lisa)
      assert_not_includes response.body, admin_student_path(users(:priya))

      get admin_students_path(q: "9123 0006")
      assert_includes response.body, admin_student_path(lisa)
      assert_not_includes response.body, admin_student_path(users(:priya))

      get admin_students_path(q: "PRIYA")
      assert_includes response.body, admin_student_path(users(:priya))
      assert_not_includes response.body, admin_student_path(lisa)

      # Whoever writes about "Chloe" is found without the parent's name: both her parents, and nobody else.
      get admin_students_path(q: "chlo")
      assert_equal [ lisa, users(:marcus) ].map { admin_student_path(_1) }.sort, css_select("a.admin-row-link").map { _1["href"] }.sort
      get admin_students_path(q: "chlo", view: "owes")
      assert_equal [ admin_student_path(lisa) ], css_select("a.admin-row-link").map { _1["href"] }

      get admin_students_path(q: "nobody here")
      assert_includes CGI.unescapeHTML(response.body), "No student matches “nobody here”."
    end
  end

  test "a student's page shows their details, year, people, money, lessons and chats" do
    lisa_with_everything
    lisa.update_column(:last_seen_at, t("2026-12-11 21:00"))
    sign_in_staff
    travel_to(t("2026-12-12 12:00")) { get admin_student_path(lisa) }
    assert_response :ok
    page = CGI.unescapeHTML(response.body)
    [ "Lisa Moh", "+6591230006", "Signs in with password", "Last seen", "This year so far", "Cancelled by them:",
      "Also a parent:", "Marcus Tan", "Daniel Reyes", "3 h package", "Sun 31 Jan 2027", "Visa ending 4242", "In use",
      "S$80 for the lesson on", "Upcoming lessons", "Past lessons", "S$80 owed", "With Daniel Reyes" ].each do |text|
      assert_includes page, text
    end
    assert_includes page, admin_chat_path(Conversation.find_by!(person: lisa))
    assert_not ChatOpening.exists?, "opening a student's page isn't logged"
  end

  test "somebody who used Google or Apple in the old app is said to, until they sign in with it here" do
    sign_in_staff
    line = lambda do
      get admin_student_path(users(:lisa))
      CGI.unescapeHTML(response.body)[/Signs in with [^·]+/].strip
    end
    users(:lisa).update_columns(v1_google_uid: "g-old", v1_apple_uid: "a-old")
    assert_equal "Signs in with password, used Google and Apple in the old app", line.call
    users(:lisa).update_columns(google_uid: "g-old")
    assert_equal "Signs in with Google and password, used Apple in the old app", line.call
  end

  test "a card saved with Google Pay reads as it does on the student's own page" do
    PaymentCard.create!(user: lisa, consent_id: "cst_gpay", brand: "visa", last4: "4242", expiry_month: 12, expiry_year: 2030,
                        issuer_country: "SG", wallet: "google_pay")
    sign_in_staff
    get admin_student_path(lisa)
    assert_select "td", text: "Google Pay (Visa ending 4242)"
  end

  test "a child's other parent who is a coach is linked to their coach page" do
    [ lisa, users(:daniel) ].each { GuardianLink.find_or_create_by!(parent: _1, learner: learners(:chloe)) }
    sign_in_staff
    get admin_student_path(lisa)
    assert_select "li", /Also a parent: .*Daniel Reyes/m do
      assert_select "a[href='#{admin_coach_path(coach_profiles(:daniel))}']", "Daniel Reyes"
    end
  end

  test "a coach has no student page" do
    sign_in_staff
    get admin_student_path(users(:daniel))
    assert_response :not_found
  end

  test "someone who stopped halfway through signing up: staff read what is missing, until it is given" do
    sign_in_staff
    kim = User.create!(email: "kim@example.sg", name: "kim", name_needed: true, apple_uid: "a-kim", roles: [])
    page = -> { get "/admin/students/#{kim.id}"; css_select("main").text.squish }

    get "/admin/students"
    assert_match(/kim kim@example.sg None yet/, css_select("tbody").text.squish)
    assert_includes page.call, "No name typed yet: this one is the start of their email. No WhatsApp number yet: write to them by email. HiCoach asks for it"

    # Moved from the old app without a name.
    kim.update!(name: "New student")
    assert_includes page.call, "No name typed yet. No WhatsApp number yet"

    kim.update!(name: "Kim Lee", name_needed: false)
    assert_includes page.call, "No WhatsApp number yet"
    assert_not_includes page.call, "No name typed yet"
    kim.update_columns(switched_off_at: Time.current)
    assert_not_includes page.call, "HiCoach asks for it", "nobody signs in to it now"
    kim.update_columns(switched_off_at: nil)
    kim.update!(whatsapp_number: "+6591230077")
    assert_not_includes page.call, "HiCoach asks for it"
  end

  # Each row of the tables of credit with nothing left to book, in order: [ credit, hours, what became of it, last day ].
  def past_credit = css_select("[aria-label='Credit with nothing left to book'] tbody tr, [aria-label='Older credit'] tbody tr").map do |row|
    cells = row.css("td")
    [ 0, 2, 3, 4 ].map { cells[_1].inner_html.gsub("<br>", "; ").gsub(/<[^>]+>/, "").squish }
  end

  test "credit with nothing left to book says whether it was used, is kept for a booked lesson, or ended" do
    lesson = ->(status, day) { create_confirmed(learner: :chloe, payer: lisa, status: status, starts_at: t("2026-12-#{day} 10:00"), ends_at: t("2026-12-#{day} 11:00")) }
    taught, ahead, let_go = lesson["completed", 10], lesson["confirmed", 20], lesson["cancelled", 21]
    both = give_credit(lisa, 120, added_at: t("2026-12-05 10:00"))
    CreditUse.create!(credit_batch: both, lesson: taught, minutes: 60, status: "used")
    CreditUse.create!(credit_batch: both, lesson: ahead, minutes: 60, status: "reserved")
    ended = give_credit(lisa, 180, source: "moved", added_at: t("2026-12-04 10:00"), expires_on: Date.new(2026, 12, 11))
    CreditUse.create!(credit_batch: ended, lesson: taught, minutes: 60, status: "used")
    CreditUse.create!(credit_batch: ended, lesson: let_go, minutes: 60, status: "returned")
    give_credit(lisa, 60, source: "weather", added_at: t("2026-12-03 10:00"), expires_on: Date.new(2026, 12, 12)) # its last day: still to book
    give_credit(users(:priya), 60, expires_on: Date.new(2026, 12, 1))
    sign_in_staff
    travel_to(t("2026-12-12 12:00")) { get admin_student_path(lisa) }

    assert_equal [ [ "2 h package added 5 Dec 2026", "2 h", "1 h used by lessons; 1 h kept for booked lessons", "Tue 1 Jan 2030" ],
                   [ "Moved from the old app added 4 Dec 2026", "3 h", "1 h used by lessons; 2 h ended, not used", "Fri 11 Dec 2026" ] ], past_credit
    assert_select "[aria-label='Credit'] tbody tr", 1
    assert_select "details", 0
  end

  test "credit a bank or a removed coach took back says so, and is never called ended" do
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 65_000, expiry_weeks: 52, payout: "per_lesson")
    bought = lambda do |paid_back|
      purchase = PackagePurchase.create!(package: package, coach_profile: daniel, sport: sports(:tennis), payer: lisa, hours: 10, price_cents: 65_000,
                                         charged_cents: 65_000, expiry_weeks: 52, payout: "per_lesson", status: "paid", paid_at: Time.current)
      give_credit(lisa, 600, package_purchase: purchase, paid_back_minutes: paid_back)
      purchase
    end
    CardDispute.create!(package_purchase: bought[600], airwallex_id: "dst_1", stage: "CHARGEBACK", status: "LOST", amount_cents: 65_000, opened_at: Time.current, credit_minutes: 600)
    sign_in_staff
    get admin_student_path(lisa)
    assert_equal [ "10 h taken when their bank took the payment back" ], past_credit.map { _1[2] }

    CardDispute.sole.destroy!
    get admin_student_path(lisa)
    assert_equal [ "10 h turned back into money, see Payments" ], past_credit.map { _1[2] }
  end

  test "the newest five are shown and older ones are folded, with the same number of questions to the database" do
    sign_in_staff
    ask = lambda do
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get admin_student_path(lisa) }
      count
    end
    gone = ->(day) { give_credit(lisa, 60, added_at: t("2026-10-0#{day} 10:00"), expires_on: Date.new(2026, 11, day)) }
    get admin_student_path(lisa)
    assert_select "h3", text: "Credit with nothing left to book", count: 0
    gone[1]
    few = ask.call
    (2..7).each(&gone)
    assert_equal few, ask.call
    assert_equal (1..7).map { "1 h package added #{_1} Oct 2026" }.reverse, past_credit.map(&:first)
    assert_select "details", 1 do
      assert_select "summary", "Older credit (2)"
      assert_select "tbody tr", 2
    end
  end

  # P45: a WhatsApp number on a second account shows staff a line to it.
  test "staff see a line when the WhatsApp number is also on another account, with a link to it" do
    lisa.update!(whatsapp_number: "+6591237777")
    sign_in_staff
    get admin_student_path(lisa)
    assert_select "#shared-whatsapp", false, "no line when the number is on one account alone"

    other = User.create!(name: "Lisa Second", email: "lisa.second@example.sg", whatsapp_number: "+6591237777")
    shut = User.create!(name: "Lisa Third", email: "lisa.third@example.sg", whatsapp_number: "+6591237777", closed_at: Time.current)
    get admin_student_path(lisa)
    assert_select "#shared-whatsapp" do
      assert_select "a[href=?]", admin_student_path(other), text: "Lisa Second"
    end
    # The email after each name (already on its own page) and "(closed)" tell two same-named people apart.
    assert_select "#shared-whatsapp", text: /Lisa Second \(lisa\.second@example\.sg\)/
    assert_select "#shared-whatsapp", text: /Lisa Third \(lisa\.third@example\.sg\) \(closed\)/
  end
end
