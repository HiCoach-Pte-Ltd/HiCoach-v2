require "test_helper"
require "support/v1_database"

# Given the made-up v1 students (test/support/v1/students.rb), what v2 holds after the import.
class Import::V1::StudentsTest < ActiveSupport::TestCase
  include V1Database::Connected

  def import(**options) = Import::V1::Run.call(write: true, **options)

  def learner(name) = Learner.find(where("students", "student-#{name}").v2_id)

  def where(v1_table, name) = V1Import.find_by!(v1_table: v1_table, v1_id: V1Database.id(name))

  def students_of(person) = moved(person).coach_profile.coach_students.includes(:learner).map { [ _1.learner.name, _1.joined_on ] }.sort

  test "a student becomes a learner who is their own payer, named as their login, with the student role" do
    import

    lisa = learner(:lisa)
    assert_equal moved(:lisa), lisa.user
    assert_equal "Lisa Moh", lisa.name
    assert_includes moved(:lisa).roles, "student"
    assert_empty lisa.guardian_links
  end

  test "the phone number becomes the WhatsApp number when it fits v2's format" do
    report = import

    assert_equal "+6591234567", moved(:lisa).whatsapp_number
    assert_equal "+6581234567", moved(:tom).whatsapp_number
    assert_nil moved(:ben).whatsapp_number
    assert_equal 1, report.tables["students"].notes["phone_did_not_fit"]
  end

  test "a coach's number doesn't move, though they are a student too: they type it after reading who sees it" do
    rows = Import::V1::Source.method(:rows)
    fits = ->(sql) { rows.call(sql).each { |row| row["phone_number"] = "9123 0099" if row["id"] == V1Database.id("student-ben") && row.key?("phone_number") } }
    report = Import::V1::Source.stub(:rows, fits) { import }

    assert moved(:ben).coach_profile
    assert_nil moved(:ben).whatsapp_number
    assert_equal "+6591234567", moved(:lisa).whatsapp_number
    assert_equal({ "coach_types_their_own_number" => 1 }, report.tables["students"].notes.slice("coach_types_their_own_number", "phone_did_not_fit"))
  end

  test "a country code typed twice, or a 0 before the number, never makes another number" do
    {
      [ "+65", "6591234567" ] => "+6591234567", [ "65", "+65 9123 4567" ] => "+6591234567", [ nil, "6591234567" ] => "+6591234567",
      [ "+65", "091234567" ] => "+6591234567", [ "+65", "65123456" ] => "+6565123456", [ "+65", "+44 7700 900123" ] => "+447700900123",
      [ "+44", "07700 900123" ] => "+447700900123", [ "+60", "12-345 6789" ] => "+60123456789", [ "0065", "9123 4567" ] => "+6591234567",
      [ "+65", "912345678" ] => nil, [ nil, "+65 9123 45678" ] => nil, [ "+65", "n/a" ] => nil
    }.each do |(code, number), kept|
      assert_equal [ kept ], [ Import::V1::Students.new.send(:whatsapp, { "phone_code" => code, "phone_number" => number }) ], "#{code} #{number}"
    end
  end

  test "two live student rows for one login are one learner, with the number of the newer row that fits" do
    import

    assert_equal learner(:chloe_one), learner(:chloe_two)
    assert_equal 1, Learner.where(user: moved(:chloe)).count
    assert_equal "+6597654321", moved(:chloe).whatsapp_number
  end

  test "a login v2 already had keeps its own learner, WhatsApp number and roles, and is a student" do
    priya = users(:priya)
    import

    assert_equal learners(:priya), learner(:priya)
    assert_equal "+6591230003", priya.reload.whatsapp_number
    assert_includes priya.roles, "student"
    assert_equal 1, Learner.where(user: priya).count
  end

  test "a coach who also learns is one login with a profile and a learner" do
    import

    ben = moved(:ben)
    assert ben.coach_profile
    assert_equal ben, learner(:ben).user
    assert_equal %w[coach student], ben.roles.sort
  end

  test "deleted students and students whose login was left out are left out" do
    report = import

    assert_equal "deleted_in_v1", where("students", "student-nora_deleted").skip_reason
    assert_equal "login_not_moved", where("students", "student-seeded").skip_reason
    assert_equal({ "deleted_in_v1" => 1, "login_not_moved" => 2 }, report.tables["students"].skipped)
    assert_equal({ "learner_already_in_v2" => 1, "same_login_as_another_student_row" => 1 }, report.tables["students"].joined)
    assert_equal 1, report.tables["students"].notes["under_18_with_own_login"]
    assert_equal 1, report.tables["students"].notes["a_parent_is_asked_for"]
    assert_equal [ true, false ], [ moved(:tom), moved(:lisa) ].map(&:parent_needed)
  end

  test "a coach's Students list has everyone they met through a booking, a wallet or a weekly lesson, from the Singapore day they first met" do
    import

    # Lisa first booked at 1am on 2 Jul in Singapore; Chloe's weekly lesson (5 Sep) came before her booking (1 Oct).
    # Alex (switched off) and Tom (no name) first booked Daniel in 2027 (test/support/v1/upcoming.rb): their first booking dates them.
    assert_equal [ [ "Alex Tan", Date.new(2027, 3, 1) ], [ "Chloe Moh", Date.new(2025, 9, 5) ], [ "Lisa Moh", Date.new(2025, 7, 2) ],
                   [ "New student", Date.new(2027, 3, 2) ], [ "Priya Lim", Date.new(2025, 10, 2) ] ],
                 students_of(:daniel)
    assert_equal [ [ "New student", Date.new(2025, 8, 10) ] ], students_of(:maya)
    assert moved(:daniel).coach_profile.coach_students.all? { _1.payer == _1.learner.user && !_1.invited_by_coach }
  end

  test "a deleted booking makes no pair, and pairs with a coach or a student left out are counted" do
    report = import

    assert_not_includes students_of(:daniel).map(&:first), "Ben Ong"
    pairs = report.tables["coach and student pairs"]
    assert_equal({ "coach_not_moved" => 1, "student_not_moved" => 2 }, pairs.skipped)
    assert_equal({ "same_learner_as_another_pair" => 1 }, pairs.joined)
  end

  test "an imported coach's Students tab lists the right people" do
    import

    overview = Coach::StudentsOverview.new(moved(:daniel).coach_profile).call
    assert_equal "5 students", overview[:count_line]
  end
end
