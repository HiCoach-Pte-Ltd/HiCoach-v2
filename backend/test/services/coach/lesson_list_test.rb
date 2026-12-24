require "test_helper"

class Coach::LessonListTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def list(name, page: 1, for_coach: coach) = Coach::LessonList.new(for_coach, list: name, page: page, now: now).call

  test "upcoming is confirmed or waiting for the student from now on, soonest first" do
    lessons(:ravi_nair_dec_14).update!(status: "waiting_for_student")
    result = list("upcoming")
    starts = result[:lessons].map { _1[:starts_at] }
    assert_equal starts.sort, starts
    assert_equal "2026-12-12T09:00:00+08:00", starts.first
    assert_equal "waiting_for_student", result[:lessons].find { _1[:id] == lessons(:ravi_nair_dec_14).id }[:status]
    assert_equal %w[confirmed waiting_for_student], result[:lessons].map { _1[:status] }.uniq.sort
  end

  test "upcoming includes a lesson that started this morning only if it starts at or after now" do
    lessons(:marcus_today).update!(starts_at: t("2026-12-12 08:45"), ends_at: t("2026-12-12 09:45"))
    assert_includes list("upcoming")[:lessons].map { _1[:id] }, lessons(:marcus_today).id
    lessons(:marcus_today).update!(starts_at: t("2026-12-12 08:44"), ends_at: t("2026-12-12 09:44"))
    assert_not_includes list("upcoming")[:lessons].map { _1[:id] }, lessons(:marcus_today).id
  end

  test "upcoming leaves out waiting requests, completed and cancelled lessons" do
    ids = list("upcoming")[:lessons].map { _1[:id] }
    assert_not_includes ids, lessons(:james_wu_request).id
    assert_not_includes ids, lessons(:priya_done).id
    assert_not_includes ids, lessons(:james_wong_cancelled).id
  end

  test "completed is latest first" do
    result = list("completed")
    starts = result[:lessons].map { _1[:starts_at] }
    assert_equal starts.sort.reverse, starts
    assert_equal [ "completed" ], result[:lessons].map { _1[:status] }.uniq
  end

  test "cancelled holds cancelled and declined lessons, latest first, with the late-cancellation flag" do
    lessons(:james_wu_request).update!(status: "declined")
    result = list("cancelled")
    assert_equal [ "James Wu", "James Wong" ], result[:lessons].map { _1[:learner_name] }
    assert_equal [ false, true ], result[:lessons].map { _1[:late_cancellation] }
  end

  test "twenty a page with next_page, null on the last page" do
    first = list("completed")
    assert_equal 20, first[:lessons].size
    assert_equal 2, first[:next_page]
    total = Lesson.where(coach_profile: coach, status: "completed").count
    last_page = (total / 20.0).ceil
    last = list("completed", page: last_page)
    assert_nil last[:next_page]
    assert_equal total - (last_page - 1) * 20, last[:lessons].size
    ids = (1..last_page).flat_map { |p| list("completed", page: p)[:lessons].map { _1[:id] } }
    assert_equal total, ids.uniq.size
  end

  test "exactly twenty lessons is one page with no next page" do
    extra = Lesson.where(coach_profile: coach, status: "completed").order(:starts_at).offset(20).pluck(:id)
    Lesson.where(id: extra).update_all(status: "cancelled")
    result = list("completed")
    assert_equal 20, result[:lessons].size
    assert_nil result[:next_page]
  end

  test "a page past the end is empty" do
    result = list("cancelled", page: 5)
    assert_equal [], result[:lessons]
    assert_nil result[:next_page]
  end

  test "a page below 1 is page 1" do
    assert_equal list("upcoming", page: 1), list("upcoming", page: 0)
  end

  test "an unknown list is refused" do
    assert_raises(Coach::LessonList::InvalidList) { list("everything") }
  end

  test "another coach's lessons never appear" do
    %w[upcoming completed cancelled].each do |name|
      assert_not_includes list(name)[:lessons].map { _1[:learner_name] }, "Nina Park"
    end
    assert_equal [ "Nina Park" ], list("upcoming", for_coach: coach_profiles(:mei))[:lessons].map { _1[:learner_name] }
    assert_equal [ "Nina Park" ], list("completed", for_coach: coach_profiles(:mei))[:lessons].map { _1[:learner_name] }
  end

  # A 1-hour class of Daniel's with these students in it.
  def group_class(starts_at, learners, **attributes)
    starts_at = t(starts_at)
    made = GroupClass.create!({ coach_profile: coach, sport: sports(:tennis), title: "Clinic", starts_at: starts_at, ends_at: starts_at + 1.hour,
                                location_name: "Kallang Tennis Centre", capacity: 4, min_students: 1,
                                rates: (1..4).to_h { [ _1.to_s, 6000 ] } }.merge(attributes))
    learners.each { made.places.create!(learner: learners(_1), payer: learners(_1).user, status: "confirmed") }
    made
  end

  def titles(name) = list(name)[:group_classes].map { [ _1[:title], _1[:joined_line], _1[:ended] ] }

  test "classes a student was in are in the lists: over, or cancelled" do
    group_class("2026-12-11 08:00", %i[marcus priya], title: "Yesterday")
    group_class("2026-12-10 08:00", [], title: "Nobody came")
    group_class("2026-12-12 08:00", %i[marcus], title: "Still on")
    group_class("2026-12-20 08:00", %i[marcus], title: "Called off", status: "cancelled", cancelled_reason: "coach")
    group_class("2026-12-21 08:00", [], title: "Taken back", status: "cancelled", cancelled_reason: "coach")
    group_class("2026-12-22 08:00", [], title: "Started by a student", status: "cancelled", cancelled_reason: "starter")

    assert_equal [ [ "Yesterday", "2 of 4 joined", "completed" ] ], titles("completed")
    assert_equal [ [ "Started by a student", "0 of 4 joined", "cancelled" ], [ "Called off", "1 of 4 joined", "cancelled" ] ], titles("cancelled")
    assert_equal [], titles("upcoming")
  end

  test "a class everybody left is with the completed ones when somebody left too late and pays, and not when leaving was free" do
    { "Left late" => 6000, "Left in time" => nil }.each do |title, cents|
      group_class("2026-12-11 08:00", %i[marcus], title: title).places.sole.update!(status: "cancelled", cancelled_at: t("2026-12-10 20:00"), late_charge_cents: cents)
    end
    assert_equal [ [ "Left late", "0 of 4 joined", "completed" ] ], titles("completed")
    assert_empty titles("cancelled")
  end

  test "a page is twenty lessons and classes together, in one order" do
    group_class("2026-12-11 23:00", %i[marcus], title: "Newest")
    first = list("completed")
    assert_equal [ 19, 1 ], [ first[:lessons].size, first[:group_classes].size ]
    pages = (1..).lazy.map { list("completed", page: _1) }.take_while { _1[:lessons].any? }.to_a
    assert_equal Lesson.where(coach_profile: coach, status: "completed").count, pages.flat_map { |page| page[:lessons].map { _1[:id] } }.uniq.size
    assert_equal 1, pages.sum { _1[:group_classes].size }
  end

  test "listing does not query once per lesson" do
    Fees.find(Fees.first.id)   # read once for the process: read here, whichever test runs first
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { list("upcoming") }
    # 11 with the "card missing" flag (Payments::CardGrace): one query for the whole list.
    # The fee the lessons were booked at isn't in the count: it is read above.
    # 13 with the changes to the weekly lessons' day and time: one query for the whole list.
    # 14 with the classes in one order with the lessons: one query for the page's ids.
    assert_operator count, :<=, 14
  end
end
