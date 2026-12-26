require "test_helper"

# Someone waited for a class and got no place (Q55): told when it has passed, and when a place every week comes free.
class GroupClasses::WaitedInVainTest < ActiveSupport::TestCase
  setup do
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    travel_to t("2026-12-11 08:45")
  end

  # A class for two on Wed 16 Dec at 8:00 am, full with Marcus and Priya. Without payments, so nothing is held.
  def full(repeats: true, title: "Clinic", hour: 8)
    asked = { starts_at: t("2026-12-16 #{hour}:00").iso8601, duration_minutes: 60, location_name: "Kallang", capacity: 2, min_students: 1, title: title,
              repeats: repeats, rates: [ 1, 2 ].map { { students: _1, hourly_rate_cents: 6000 } } }
    GroupClasses::Create.new(coach_profiles(:daniel), ActionController::Parameters.new(asked), now: Time.current).call
                        .tap { |made| %i[marcus priya].each { join(made, _1) } }
  end

  def join(group_class, user) = GroupClasses::Join.new(group_class, users(user), now: Time.current, myself: true).call
  def wait(group_class, user, **who) = GroupClasses::JoinWaitingList.new(group_class, users(user), way: "tell", now: Time.current, **(who.presence || { myself: true })).call
  def leave(group_class, user, scope) = GroupClasses::Leave.new(group_class, users(user), learner_id: Learner.find_by!(user: users(user)).id, scope: scope, now: Time.current).call
  def told(user, kind) = Notification.where(user: users(user), kind: kind).order(:created_at)
  def run_at(time) = travel_to(t(time)) { GiveClassPlacesJob.perform_now }
  def words(notice) = Push::Words.for(notice).then { |said| [ said.title, said.body, said.address ] }
  def week(group_class, number) = group_class.group_class_series.group_classes.order(:starts_at)[number]

  test "whoever waited for a class and got no place is told once when it has started" do
    group_class = full(repeats: false)
    wait(group_class, :nina)
    wait(group_class, :lisa, myself: true, child_names: [ "Chloe" ])
    run_at("2026-12-16 07:58")
    assert_empty Notification.where(kind: "class_wait_passed")

    2.times { run_at("2026-12-16 08:08") }
    assert_equal [ "No place in the class", "You didn't get a place in Clinic on Wed 16 Dec, 8:00 am.", "/my/home" ], words(told(:nina, "class_wait_passed").sole)
    assert_equal "You and Chloe didn't get a place in Clinic on Wed 16 Dec, 8:00 am.", words(told(:lisa, "class_wait_passed").sole)[1]
    assert_empty GroupClassWait.waiting
  end

  { "a lesson the coach accepts there" => lambda {
      lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"), status: "waiting_for_coach")
      Requests::AcceptBooking.new(coach_profiles(:daniel), lesson, now: Time.current).call
    },
    "joining, which finds the time taken" => lambda {
      create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"))
      assert_equal :taken, join(GroupClass.find_by!(title: "Clinic"), :alex).status
    } }.each do |what, take|
    test "whoever waited for a class that everybody left is told too when its time is taken by #{what}" do
      group_class = full(repeats: false)
      wait(group_class, :nina)
      GroupClasses::JoinWaitingList.new(group_class, users(:lisa), way: "automatic", now: Time.current, myself: true).call
      %i[marcus priya].each { leave(group_class, _1, "this_class") }
      instance_exec(&take)
      assert_equal "taken", group_class.reload.status

      run_at("2026-12-16 07:58")
      assert_empty Notification.where(kind: %w[class_wait_passed class_place_open])
      2.times { run_at("2026-12-16 08:08") }
      %i[nina lisa].each { |user| assert_equal "You didn't get a place in Clinic on Wed 16 Dec, 8:00 am.", words(told(user, "class_wait_passed").sole)[1] }
      assert_empty GroupClassWait.waiting
    end
  end

  test "nobody is told who had a place offered, left the list, or whose class was cancelled or is long past" do
    offered = full
    wait(offered, :nina)
    wait(offered, :lisa)
    GroupClasses::WaitingList.leave(offered, users(:lisa), Learner.find_by!(user: users(:lisa)).id, now: Time.current)
    travel_to(t("2026-12-15 08:00")) { leave(offered, :marcus, "this_class") }
    run_at("2026-12-15 08:08")
    assert_equal 1, told(:nina, "class_place_open").count
    run_at("2026-12-16 08:08")

    late = week(offered, 1)
    GroupClassWait.create!(group_class: late, learner: Learner.find_by!(user: users(:lisa)), payer: users(:lisa), way: "tell")
    run_at("2026-12-24 08:01")
    assert_empty Notification.where(kind: %w[class_wait_passed class_every_week_open])
  end

  test "beside someone who got no place, whoever still has one offered as the class starts isn't told they got none" do
    group_class = full(repeats: false)
    wait(group_class, :nina)
    travel_to(t("2026-12-15 08:00")) { leave(group_class, :marcus, "this_class") }
    run_at("2026-12-15 08:08")
    assert_equal 1, told(:nina, "class_place_open").count
    GroupClassWait.create!(group_class: group_class, learner: Learner.find_by!(user: users(:alex)), payer: users(:alex), way: "tell")
    run_at("2026-12-16 08:08")
    assert_equal [ 0, 1 ], %i[nina alex].map { told(_1, "class_wait_passed").count }
  end

  test "whoever was told of a place that somebody else took first, or stood behind the one who got it, is told they got none" do
    group_class = full(repeats: false)
    wait(group_class, :nina)
    travel_to(t("2026-12-15 08:00")) { leave(group_class, :marcus, "this_class") }
    run_at("2026-12-15 08:08")
    assert_equal 1, told(:nina, "class_place_open").count
    travel_to(t("2026-12-15 09:00")) { join(group_class.reload, :alex) }
    run_at("2026-12-16 08:08")
    assert_equal "You didn't get a place in Clinic on Wed 16 Dec, 8:00 am.", words(told(:nina, "class_wait_passed").sole)[1]
  end

  test "news of a place every week isn't promised when the weekly class has ended, nor to someone in it every week" do
    group_class = full
    travel_to(t("2026-12-15 08:00")) { leave(group_class, :marcus, "this_class") }
    group_class.places.create!(learner: Learner.find_by!(user: users(:alex)), payer: users(:alex), status: "confirmed")
    travel_to(t("2026-12-15 08:05")) { %i[marcus nina].each { wait(group_class, _1) } }
    run_at("2026-12-16 08:08")
    assert_equal "You didn't get a place in Clinic on Wed 16 Dec, 8:00 am.", words(told(:marcus, "class_wait_passed").sole)[1]
    assert_match(/We'll tell you/, words(told(:nina, "class_wait_passed").sole)[1])

    last = week(group_class, 1)
    wait(last, :lisa)
    last.group_class_series.group_classes.where("starts_at > ?", last.starts_at).update_all(status: "cancelled")
    run_at("2026-12-23 08:08")
    assert_equal "You didn't get a place in Clinic on Wed 23 Dec, 8:00 am.", words(told(:lisa, "class_wait_passed").sole)[1]
  end

  test "a place every week that comes free later is told once to who waited, and again only after the class was full" do
    first = full
    wait(first, :nina)
    run_at("2026-12-16 08:08")
    assert_equal "You didn't get a place in Clinic on Wed 16 Dec, 8:00 am. We'll tell you if a place for every week comes free.",
                 words(told(:nina, "class_wait_passed").sole)[1]
    assert_empty told(:nina, "class_every_week_open"), "it is full every week"

    second = week(first, 1)
    travel_to(t("2026-12-17 08:00")) { leave(second, :marcus, "this_class") }
    run_at("2026-12-17 08:08")
    assert_empty told(:nina, "class_every_week_open"), "one week is free, not every week"

    travel_to(t("2026-12-18 08:00")) { leave(week(first, 2), :marcus, "every_week") }
    2.times { run_at("2026-12-18 08:08") }
    assert_equal [ "A place is free in Clinic with Daniel",
                   "A place is free in Clinic with Daniel every Wednesday, from Wed 23 Dec, 8:00 am. It isn't kept for you: the first to join the class gets it.",
                   "https://hicoach.app/g/#{first.shared_code}" ], words(told(:nina, "class_every_week_open").sole)

    travel_to(t("2026-12-19 08:00")) { join(second.reload, :alex) }
    travel_to(t("2026-12-20 08:00")) { leave(second, :alex, "every_week") }
    run_at("2026-12-20 08:08")
    assert_equal 2, told(:nina, "class_every_week_open").count

    travel_to(t("2026-12-21 08:00")) { join(second.reload, :nina) }
    travel_to(t("2026-12-22 08:00")) { leave(second, :priya, "every_week") }
    run_at("2026-12-22 08:08")
    assert_equal 2, told(:nina, "class_every_week_open").count, "she comes every week herself"
  end

  test "while HiCoach is closed for a short while nobody is told of a place every week, and once it is open they are" do
    first = full
    wait(first, :nina)
    run_at("2026-12-16 08:08")
    travel_to(t("2026-12-18 08:00")) { leave(week(first, 2), :marcus, "every_week") }
    pause = Pause.create!(reason: "A fault", started_at: t("2026-12-18 08:01"))
    run_at("2026-12-18 08:08")
    assert_empty told(:nina, "class_every_week_open")

    pause.update!(ended_at: t("2026-12-18 09:00"))
    run_at("2026-12-18 09:08")
    assert_equal 1, told(:nina, "class_every_week_open").count
  end

  test "a place every week isn't told while somebody who comes once has the next class's last place" do
    first = full
    wait(first, :nina)
    run_at("2026-12-16 08:08")
    second = week(first, 1)
    travel_to(t("2026-12-17 08:00")) { leave(second, :marcus, "every_week") }
    second.places.create!(learner: Learner.find_by!(user: users(:alex)), payer: users(:alex), status: "confirmed")
    run_at("2026-12-17 08:08")
    assert_empty told(:nina, "class_every_week_open")

    run_at("2026-12-23 08:08")
    assert_match(/every Wednesday, from Wed 30 Dec, 8:00 am/, words(told(:nina, "class_every_week_open").sole)[1])
  end

  test "news of one weekly class leaves those who waited for another to be told of theirs" do
    first, other = full, full(title: "Rally", hour: 10)
    wait(first, :nina)
    wait(other, :lisa)
    run_at("2026-12-16 10:08")
    travel_to(t("2026-12-17 08:00")) { leave(week(first, 1), :marcus, "every_week") }
    run_at("2026-12-17 08:08")
    assert_equal [ 1, 0 ], %i[nina lisa].map { told(_1, "class_every_week_open").count }

    travel_to(t("2026-12-18 08:00")) { leave(week(other, 1), :marcus, "every_week") }
    run_at("2026-12-18 08:08")
    assert_equal [ 1, 1 ], %i[nina lisa].map { told(_1, "class_every_week_open").count }
  end

  test "a place every week isn't told to someone the class is hidden from, whose account is off, or who waited over 6 months ago" do
    first = full
    %i[nina lisa alex].each { wait(first, _1) }
    run_at("2026-12-16 08:08")
    GroupClassHiding.create!(group_class_series: first.group_class_series, learner: Learner.find_by!(user: users(:nina)))
    users(:lisa).update_columns(switched_off_at: Time.current)
    GroupClassWait.where(payer: users(:alex)).update_all(ended_at: t("2026-06-01 08:00"))
    travel_to(t("2026-12-17 08:00")) { leave(week(first, 1), :marcus, "every_week") }
    run_at("2026-12-17 08:08")
    assert_empty Notification.where(kind: "class_every_week_open")
  end
end
