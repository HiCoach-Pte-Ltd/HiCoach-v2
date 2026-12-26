require "test_helper"

# Two families with the same coach, in the same weekly class: what Chloe has in it is Lisa's, and nothing of it is on
# Nina's Home, on her page of the class or in her answers. Nina's only lesson is with Mei. Sat 12 Dec 2026, 8:45 am.
class AnotherFamilyTest < ActiveSupport::TestCase
  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
  end

  def now = Time.current
  def daniel = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def nina = users(:nina)
  def chloe = learners(:chloe)

  # Every Wednesday at 8:00 am from 16 Dec, for up to 4. Returns the first week's class.
  def weekly_class(**overrides)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre", capacity: 4,
               min_students: 1, title: "Juniors", rates: (1..4).map { { students: _1, hourly_rate_cents: 10_000 - 1000 * _1 } } }.merge(overrides)
    GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: now).call
  end

  def weeks(group_class) = group_class.group_class_series.group_classes.order(:starts_at)
  def join_chloe(group_class, **) = GroupClasses::Join.new(group_class, lisa, now: now, child_names: [ "Chloe" ], **).call
  def place(group_class, **) = group_class.places.create!(learner: chloe, payer: lisa, status: "confirmed", **)
  def wait(group_class, **) = GroupClassWait.create!(group_class: group_class, learner: chloe, payer: lisa, way: "tell", **)
  def leave(user, group_class, scope) = GroupClasses::Leave.new(group_class, user, learner_id: chloe.id, scope: scope, now: now)

  def refused(code, &) = assert_equal(code, assert_raises(Requests::Refused, &).code)

  test "nobody else gives up a child's place, or is told that it was given up" do
    group_class = weekly_class
    join_chloe(group_class)
    %w[this_class every_week].each { |scope| refused("class_no_place") { leave(nina, group_class, scope).call } }
    assert_equal [ [ "confirmed" ], [ "confirmed" ] ], [ GroupClassMember.where(learner: chloe), group_class.places ].map { _1.pluck(:status) }

    leave(lisa, group_class, "every_week").call
    %w[this_class every_week].each do |scope|
      assert_nil leave(nina, group_class, scope).given_up, scope
      assert leave(lisa, group_class, scope).given_up, scope
    end
  end

  test "a child's place in line is their family's to change, and nobody else reads what became of it" do
    group_class = weekly_class
    waiting = wait(group_class)
    line = GroupClasses::WaitingList
    refused("class_not_in_line") { line.change_way(group_class, nina, chloe.id, way: "automatic", now: now) }
    assert_equal [ "tell", lisa ], [ waiting.reload.way, waiting.payer ]

    in_line = ->(user) { GroupClasses::JoinWaitingList.new(group_class, user, way: "tell", now: now, child_names: [ "Chloe" ]).in_line_already? }
    assert_equal [ true, false ], [ lisa, nina ].map(&in_line)
    { "left" => :left?, "given" => :given? }.each do |status, asked|
      waiting.update!(status: status)
      assert_equal [ true, false ], [ lisa, nina ].map { line.public_send(asked, group_class, _1, chloe.id) }, status
    end
  end

  test "the class's page says which other weeks a family has a place in, to that family only" do
    first, second = weeks(weekly_class).first(2)
    place(second)
    pages = [ lisa, nina ].map { GroupClasses::Page.new(first, _1, now: now) }
    assert_equal [ [ "Chloe has a place on Wed 23 Dec." ], [] ], pages.map { |page| page.other_weeks.map(&:first) }
  end

  test "the app opens a class for the family with a place, a week of it or a place in line, now or before" do
    first, second = weeks(weekly_class).first(2)
    find = ->(user, group_class, **had) { Student::App::ClassScreen.find(user, group_class.id, now: now, **had) }
    readers = ->(group_class, **had) { [ lisa, nina ].select { find.(_1, group_class, **had) } }

    member = GroupClassMember.create!(group_class_series: first.group_class_series, learner: chloe, payer: lisa, status: "confirmed")
    assert_equal [ lisa ], readers.(first)
    member.destroy!
    assert_empty readers.(first)

    waiting = wait(first, status: "left")
    assert_equal [ [], [ lisa ] ], [ readers.(first), readers.(first, had: true) ]
    waiting.destroy!

    # A later week's own address on hicoach.app is for whoever has a place in that week.
    place(second)
    GroupClassMember.create!(group_class_series: first.group_class_series, learner: Learner.find_by!(user: nina), payer: nina, status: "confirmed")
    lisas, ninas = [ lisa, nina ].map { Student::App::ClassScreen.new(second, _1, now: now).call.fetch(:web_url) }
    assert_not_equal lisas, ninas
    assert_equal second.url, ninas
  end

  test "Home has a family's own waiting lists, classes to answer about and coaches, and nobody else's" do
    group_class = weekly_class
    wait(group_class)
    asked = place(weeks(group_class).second)
    Disagreement.create!(group_class_place: asked, side: "coach", opened_by: daniel.user, opened_at: now, reason: "She came late.")
    lisas, ninas = [ lisa, nina ].map { Student::Agenda.new(_1, now: now) }
    assert_equal [ [ chloe ], [ asked ], [ daniel ] ], [ lisas.waits.map { _1.record.learner }, lisas.disagreements, lisas.coaches ]
    assert_equal [ [], [], [ coach_profiles(:mei) ] ], [ ninas.waits, ninas.disagreements, ninas.coaches ]
  end

  test "staff read a person's own classes on their page and in the copy of their data" do
    Lesson.where(payer: [ lisa, nina ]).update_all(status: "cancelled")
    place(weekly_class)
    lisas, ninas = [ lisa, nina ].map { Admin::PhoneNotices.next_lesson_reminder(_1, now: now) }
    assert lisas
    assert_nil ninas

    staff = User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: [ "admin" ], password: "correct-horse")
    StaffMember.create!(email: staff.email, user: staff, approves_payouts: true)
    classes = ->(user) { Admin::DataCopy.make(user, by: staff, now: now).sections.find { _1.title == "Your lessons" }.rows.count { |row| row.join(" ").include?("group class") } }
    assert_equal [ 1, 0 ], [ lisa, nina ].map(&classes)
  end

  test "a reminder for a parent goes no more once another parent has removed them" do
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [ "parent" ], password: "correct-horse")
    ParentLinks.accept(ParentLinks.create(lisa, chloe, now: now), tom, now: now)
    lesson = lessons(:chloe_dec_19)
    kind = Reminders::Coming::LESSON
    Reminder.create!(user: tom, kind: kind, record_id: lesson.id, reminded_at: Reminders::Coming.moment(Reminders::Coming.closes_at(lesson)))
    assert Reminders::Coming.again(tom, kind, lesson.id, now: now)

    ParentLinks.remove(lisa, chloe, tom.id)
    assert_nil Reminders::Coming.again(tom, kind, lesson.id, now: now)
  end
end
