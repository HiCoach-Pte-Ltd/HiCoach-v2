require "test_helper"
require_relative "admin_test_helper"
require Rails.root.join("test/support/review_world")

# Reviews in the admin panel (spec, "Find a coach, 14 Dec 2026"; slice 11, piece 5b): the reviews coaches
# reported, oldest first, and those dealt with; every review of a coach on the coach's page; hiding with a
# reason, showing again and leaving a report, each through Reviews::Hide, Show and Leave.
class AdminReviewsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper
  include ReviewWorld

  NOW = ActiveSupport::TimeZone["Asia/Singapore"].parse("2026-12-14 10:00")

  def daniel = coach_profiles(:daniel)
  def report(review, reason: nil, at: NOW - 1.hour) = ReviewReport.create!(review: review, reporter: users(:daniel), reason: reason, created_at: at)
  def rows = css_select("table.admin-table tbody tr")

  setup do
    travel_to NOW
    @sam = sign_in_staff
  end

  test "the reported list has the open reports, oldest first, each with the coach, the review as written and the reason" do
    older = make_review(daniel, name: "Ana Lim", stars: 2, words: "Late twice.", at: NOW - 3.days)
    newer = make_review(daniel, name: "Ben Ong", stars: 1, at: NOW - 2.days)
    left = make_review(daniel, name: "Cara Goh", stars: 3, at: NOW - 2.days)
    report(newer, at: NOW - 1.hour)
    report(older, reason: "Not my student.", at: NOW - 5.hours)
    ::Reviews::Leave.call(report: report(left), staff: @sam, now: NOW)

    get "/admin/reviews"
    assert_response :ok
    assert_select "h1", "Reviews"
    assert_equal 2, rows.size, "only open reports"
    first, second = rows
    assert_select first, "a[href='/admin/coaches/#{daniel.id}#reviews']", "Daniel Reyes"
    assert_select first, "a[href='/admin/students/#{older.author_id}']", "Ana Lim"
    assert_includes first.text, "2 stars"
    assert_includes first.text, "Late twice."
    assert_includes first.text, "Last changed Fri 11 Dec 2026"
    assert_includes first.text, "Mon 14 Dec 2026, 5:00 am"
    assert_includes first.text, "Not my student."
    assert_includes first.text.squish, "5:00 am, by Daniel Reyes"
    assert_includes second.text, "Ben Ong"
    assert_includes second.text, "No reason given"
    assert_not_includes response.body, "Cara Goh"
    assert_select "nav.admin-nav a[href='/admin/reviews']", "Reviews (2)"
  end

  test "a review's author on the staff list is named with no link, as they have no page" do
    review = make_review(daniel, name: "Ana Lim", words: "Late twice.")
    report(review)
    StaffMember.create!(email: "ana@hicoach.app", user: review.author)

    get "/admin/reviews"
    assert_includes rows.sole.text, "Ana Lim"
    assert_select "a[href='/admin/students/#{review.author_id}']", count: 0
  end

  test "the coach's page shows every open report of a review with who sent it, and Leave it closes them all" do
    review = make_review(daniel, words: "Rude.")
    report(review, reason: "Not true.", at: NOW - 2.hours)
    lisas = ReviewReport.create!(review: review, reporter: users(:lisa), reason: "Bad words.", created_at: NOW - 1.hour)

    get "/admin/coaches/#{daniel.id}"
    states = css_select("#review-#{review.id} .admin-review-state").map { _1.text.squish }
    assert_equal [ "Reported Mon 14 Dec 2026, 8:00 am by Daniel Reyes: Not true.",
                   "Reported Mon 14 Dec 2026, 9:00 am by #{users(:lisa).name}: Bad words." ], states
    assert_select "#review-#{review.id} a[href='/admin/students/#{users(:lisa).id}']"

    post "/admin/review_reports/#{lisas.id}/leave", params: { from: "coach" }
    assert_equal 0, ReviewReport.open.count
  end

  test "staff see who wrote an anonymous review, marked, in the reported list and on the coach's page" do
    anonymous = make_review(daniel, name: "Ana Lim")
    anonymous.update!(anonymous: true)
    named = make_review(daniel, name: "Ben Ong")
    report(anonymous)
    report(named)
    [ "/admin/reviews", "/admin/coaches/#{daniel.id}" ].each do |path|
      get path
      heads = css_select(".admin-review-head").map { _1.text.squish }
      assert_equal [ true ], heads.grep(/Ana Lim/).map { _1.include?("Anonymous: only staff see the name") }
      assert_equal [ false ], heads.grep(/Ben Ong/).map { _1.include?("Anonymous") }
    end
  end

  test "hiding from the list needs a reason; the review is hidden, its report closes and moves to Dealt with" do
    review = make_review(daniel, words: "Rude.")
    open = report(review)

    post "/admin/reviews/#{review.id}/hide", params: { reason: "Insults the coach." }
    assert_redirected_to "/admin/reviews"
    assert_equal "Review hidden.", flash[:notice]
    review.reload
    assert_equal [ NOW, @sam, "Insults the coach." ], [ review.hidden_at, review.hidden_by, review.hidden_reason ]
    assert_equal [ "hidden", @sam, NOW ], [ open.reload.outcome, open.handled_by, open.handled_at ]

    follow_redirect!
    assert_select "p.admin-empty", "No reports are waiting."
    get "/admin/reviews", params: { view: "dealt_with" }
    assert_includes rows.sole.text, "Hidden by Sam Staff, Mon 14 Dec 2026, 10:00 am"
  end

  test "hiding with no reason, or one too long, is refused in the service's words, with what was typed kept" do
    review = make_review(daniel)
    report(review)

    post "/admin/reviews/#{review.id}/hide", params: { reason: "   " }
    assert_redirected_to "/admin/reviews"
    assert_equal ::Reviews::Hide::REASON_NEEDED, flash[:alert]
    assert_not review.reload.hidden?

    long = "x" * (ReviewReport::REASON_MAX + 1)
    post "/admin/reviews/#{review.id}/hide", params: { reason: long }
    follow_redirect!
    assert_select "p.admin-flash-error", ::Reviews::REASON_LONG
    assert_select "input[name=reason][aria-invalid=true][value='#{long}']"
    assert_not review.reload.hidden?
    assert_equal 1, ReviewReport.open.count

    post "/admin/reviews/#{review.id}/hide", params: { reason: "\u{1F600}" * 600 }
    assert_redirected_to "/admin/reviews"
    assert_equal ::Reviews::REASON_LONG, flash[:alert]
    follow_redirect!
    assert_select "input[name=reason][aria-invalid=true][value='']"
  end

  test "leaving a report another staff member already closed by hiding says so" do
    review = make_review(daniel)
    open = report(review)
    ::Reviews::Hide.call(review: review, staff: @sam, reason: "Names another student.", now: NOW)

    post "/admin/review_reports/#{open.id}/leave"
    assert_equal "Already dealt with.", flash[:notice]
    assert_equal "hidden", open.reload.outcome
  end

  test "a review two people reported is one row and counts once, waiting and dealt with, and a later report is a row of its own" do
    review = make_review(daniel, words: "Rude.")
    report(review, reason: "Not true.", at: NOW - 2.hours)
    lisas = ReviewReport.create!(review: review, reporter: users(:lisa), reason: "Bad words.", created_at: NOW - 1.hour)
    both = lambda do |row|
      assert_match(/8:00 am, by Daniel Reyes Not true\. .*9:00 am, by #{users(:lisa).name} Bad words\./, row.text.squish)
    end

    get "/admin/reviews"
    both.call(rows.sole)
    assert_select "nav.admin-nav a[href='/admin/reviews']", "Reviews (1)"
    assert_select ".admin-tabs .admin-count", "1"

    post "/admin/review_reports/#{lisas.id}/leave"
    travel 1.hour
    report(review, reason: "Still there.", at: NOW)
    get "/admin/reviews"
    assert_includes rows.sole.text, "Still there."
    assert_not_includes rows.sole.text, "Bad words."
    get "/admin/reviews", params: { view: "dealt_with" }
    both.call(rows.sole)
  end

  test "past the oldest 100 open reports, the list says so" do
    (Admin::ReviewsController::LIST_SIZE + 1).times { report(make_review(daniel)) }
    get "/admin/reviews"
    assert_equal 100, rows.size
    assert_select "p.admin-hint", "Showing the oldest 100. Deal with these to see the rest."
  end

  test "leaving a report closes it as left, keeps the review showing, and Dealt with says who and when" do
    review = make_review(daniel)
    open = report(review)

    post "/admin/review_reports/#{open.id}/leave"
    assert_redirected_to "/admin/reviews"
    assert_equal "Report left.", flash[:notice]
    assert_equal [ "left", @sam, NOW ], [ open.reload.outcome, open.handled_by, open.handled_at ]
    assert_not review.reload.hidden?

    get "/admin/reviews"
    assert_select "p.admin-empty", "No reports are waiting."
    assert_select "nav.admin-nav a[href='/admin/reviews']", "Reviews"
    get "/admin/reviews", params: { view: "dealt_with" }
    assert_includes rows.sole.text, "Left by Sam Staff, Mon 14 Dec 2026, 10:00 am"
  end

  test "the report dealt with last stands first under Dealt with" do
    [ "Ana Lim", "Ben Ong" ].each_with_index do |name, i|
      open = report(make_review(daniel, name: name), at: NOW - (5 - i).hours)
      travel 1.hour
      post "/admin/review_reports/#{open.id}/leave"
    end
    get "/admin/reviews", params: { view: "dealt_with" }
    assert_equal [ "Ben Ong", "Ana Lim" ], rows.map { _1.text[/Ana Lim|Ben Ong/] }
  end

  test "the coach's page lists every review, the last changed first, each with its state and open report" do
    shown = make_review(daniel, name: "Ana Lim", words: "Great coach.", at: NOW - 1.day)
    hidden = make_review(daniel, name: "Ben Ong", at: NOW - 2.days)
    ::Reviews::Hide.call(review: hidden, staff: @sam, reason: "Spam.", now: NOW - 1.hour)
    report(shown, reason: "Never met them.")

    get "/admin/coaches/#{daniel.id}"
    assert_response :ok
    section = css_select("section#reviews").sole
    assert_select section, "h2", "Reviews: 2"
    first, second = css_select(section, "tbody tr")
    assert_includes first.text, "Ana Lim"
    assert_select first, ".admin-pill", "Shown"
    assert_includes first.text, "Reported Mon 14 Dec 2026, 9:00 am by Daniel Reyes: Never met them."
    assert_select first, "button", text: "Leave it"
    assert_select first, "input[name=reason]"
    assert_includes second.text, "Ben Ong"
    assert_includes second.text, "Hidden by Sam Staff on Mon 14 Dec 2026: Spam."
    assert_select second, "button", text: "Show again"
    assert_select second, "input[name=reason]", 0
  end

  test "hiding and showing again from the coach's page come back to it, and the record keeps both" do
    review = make_review(daniel)

    post "/admin/reviews/#{review.id}/hide", params: { reason: "Off topic.", from: "coach" }
    assert_redirected_to "/admin/coaches/#{daniel.id}#reviews"
    travel 1.hour
    post "/admin/reviews/#{review.id}/show_again", params: { from: "coach" }
    assert_redirected_to "/admin/coaches/#{daniel.id}#reviews"
    assert_equal "Review shown again.", flash[:notice]

    review.reload
    assert_equal [ nil, nil, nil ], [ review.hidden_at, review.hidden_by, review.hidden_reason ]
    log = review.moderations.order(:created_at).map { [ _1.action, _1.staff, _1.created_at, _1.reason ] }
    assert_equal [ [ "hidden", @sam, NOW, "Off topic." ], [ "shown", @sam, NOW + 1.hour, nil ] ], log

    follow_redirect!
    row = css_select("section#reviews tbody tr").sole
    assert_select row, ".admin-pill", "Shown"
    assert_includes row.text, "Hidden by Sam Staff, Mon 14 Dec 2026, 10:00 am: Off topic."
    assert_includes row.text, "Shown again by Sam Staff, Mon 14 Dec 2026, 11:00 am"
  end

  test "the same form sent twice does nothing more" do
    review = make_review(daniel)
    open = report(review)
    post "/admin/review_reports/#{open.id}/leave"
    travel 1.minute
    post "/admin/review_reports/#{open.id}/leave"
    assert_equal "Report left.", flash[:notice]
    assert_equal NOW, open.reload.handled_at

    2.times { post "/admin/reviews/#{review.id}/hide", params: { reason: "Spam." } }
    assert_equal "Review hidden.", flash[:notice]
    assert_equal NOW + 1.minute, review.reload.hidden_at
    2.times { post "/admin/reviews/#{review.id}/show_again" }
    assert_equal "Review shown again.", flash[:notice]
    # Once each. Both are made in the same frozen minute, so the time can't put them in order.
    assert_equal %w[hidden shown], review.moderations.pluck(:action).sort
  end

  test "on an older page, a review a colleague already hid or showed again says who did, and keeps their reason" do
    review = make_review(daniel)
    ana = User.create!(email: "ana@hicoach.app", name: "Ana Ong", password: "correct-horse")
    ::Reviews::Hide.call(review: review, staff: ana, reason: "Names another student", now: NOW)
    post "/admin/reviews/#{review.id}/hide", params: { reason: "Spam." }
    assert_equal "Already hidden by Ana Ong on Mon 14 Dec 2026, 10:00 am: Names another student. The reason you typed wasn't kept.", flash[:alert]
    assert_equal "Names another student", review.reload.hidden_reason

    ::Reviews::Show.call(review: review, staff: ana, now: NOW)
    post "/admin/reviews/#{review.id}/show_again"
    assert_equal "Already shown again by Ana Ong on Mon 14 Dec 2026, 10:00 am.", flash[:notice]
  end

  test "the coach's page shows the newest 20 reviews, with a link to all of them" do
    (1..21).each { |n| make_review(daniel, name: "Ana#{n} Tan", at: NOW - n.hours) }

    get "/admin/coaches/#{daniel.id}"
    assert_select "section#reviews tbody tr", 20
    assert_not_includes response.body, "Ana21 Tan"
    all = css_select("section#reviews a").find { _1.text == "All 21 reviews" }
    assert_equal "/admin/coaches/#{daniel.id}?reviews=all#reviews", all&.[]("href")

    get "/admin/coaches/#{daniel.id}", params: { reviews: "all" }
    assert_select "section#reviews tbody tr", 21
  end

  test "a signed-out visitor goes to the admin sign-in and changes nothing" do
    review = make_review(daniel)
    delete "/admin/sign_in"

    get "/admin/reviews"
    assert_redirected_to "/admin/sign_in"
    post "/admin/reviews/#{review.id}/hide", params: { reason: "Spam." }
    assert_redirected_to "/admin/sign_in"
    assert_not review.reload.hidden?
  end

  test "a review hidden here leaves the coach's public booking page" do
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    review = make_review(daniel, name: "Ana Lim", words: "Sells rackets on the side.")
    get "/daniel-reyes"
    assert_includes response.body, "Sells rackets on the side."

    post "/admin/reviews/#{review.id}/hide", params: { reason: "Advert." }
    get "/daniel-reyes"
    assert_not_includes response.body, "Sells rackets on the side."
    assert_includes response.body, "No reviews yet"
  end
end
