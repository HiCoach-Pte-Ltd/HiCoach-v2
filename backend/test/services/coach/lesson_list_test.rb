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

  test "listing does not query once per lesson" do
    Fees.find(Fees.first.id)   # read once for the process: read here, whichever test runs first
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { list("upcoming") }
    # 11 with the "card missing" flag (Payments::CardGrace): one query for the whole list.
    # The fee the lessons were booked at isn't in the count: it is read above.
    # 13 with the changes to the weekly lessons' day and time: one query for the whole list.
    assert_operator count, :<=, 13
  end
end
