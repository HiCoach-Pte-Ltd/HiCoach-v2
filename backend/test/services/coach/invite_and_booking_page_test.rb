require "test_helper"

# The booking page address, the Invite list, finding a student and editing a lesson's details
# (spec, "Link addresses", "Class title and notes" and "Lesson links and Invite: answers of 7 Dec 2026").
module Coach
  class InviteAndBookingPageTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    def refusal_code
      yield
      nil
    rescue ::Requests::Refused => e
      e.code
    end

    test "the booking page address and its message" do
      page = BookingPage.new(coach).call
      assert_equal "daniel-reyes", page[:slug]
      assert_equal "https://hicoach.app/daniel-reyes", page[:url]
      assert_equal "Hi, I've moved my bookings to HiCoach. Book your next lesson with me here: hicoach.app/daniel-reyes", page[:message]
    end

    test "changing the address keeps the old one for this coach only" do
      BookingPage.new(coach).change!("Coach-Daniel")
      assert_equal "coach-daniel", coach.reload.slug
      assert_equal [ "daniel-reyes" ], coach.old_slugs.map(&:slug)

      other = coach_profiles(:mei)
      assert_equal "address_taken", refusal_code { BookingPage.new(other).change!("daniel-reyes") }
      assert_equal "address_taken", refusal_code { BookingPage.new(other).change!("coach-daniel") }

      BookingPage.new(coach).change!("daniel-reyes")
      assert_equal "daniel-reyes", coach.reload.slug
      assert_equal [ "coach-daniel" ], coach.old_slugs.map(&:slug)
    end

    test "an address must be 3 to 30 letters, numbers and single hyphens, and not one of the site's own words" do
      %w[dr -daniel daniel- dan--iel dan_iel explore l admin].each do |slug|
        assert_equal "address_format", refusal_code { BookingPage.new(coach).change!(slug) }, slug
      end
      assert_equal "address_format", refusal_code { BookingPage.new(coach).change!("a" * 31) }
    end

    test "a new coach's address skips one another coach used to have" do
      CoachProfileOldSlug.create!(coach_profile: coach, slug: "daniel-reyes-2")
      profile = CoachProfile.create!(user: users(:daniel_two))
      assert_equal "daniel-reyes-3", profile.slug
    end

    test "the Invite list: each student gets the message with their own name, ready for WhatsApp" do
      list = InviteList.new(coach, now: now)
      marcus = list.add!(name: " Marcus  Tan ", mobile: "9123 4567")
      assert_equal "Marcus Tan", marcus[:name]
      assert_equal "+6591234567", marcus[:mobile]
      assert_equal "Hi Marcus, I've moved my bookings to HiCoach. Book your next lesson with me here: hicoach.app/daniel-reyes",
                   marcus[:message]
      assert marcus[:whatsapp_url].start_with?("https://wa.me/6591234567?text=Hi%20Marcus%2C")
      assert_not marcus[:sent]

      assert list.sent!(marcus[:id])[:sent]
      lisa = list.add!(name: "Lisa Moh", mobile: "+65 8765-2210")
      assert_equal [ [ "Marcus Tan", true ], [ "Lisa Moh", false ] ], list.call[:students].map { [ _1[:name], _1[:sent] ] }
      assert_equal 1, list.call[:sent_count]

      list.remove!(lisa[:id])
      assert_equal [ "Marcus Tan" ], list.call[:students].map { _1[:name] }
    end

    test "the Invite list refuses a missing name or a short number, and clears entries after 90 days" do
      list = InviteList.new(coach, now: now)
      assert_equal "invite_name", refusal_code { list.add!(name: " ", mobile: "91234567") }
      assert_equal "invite_mobile", refusal_code { list.add!(name: "Marcus", mobile: "1234") }

      travel_to(now) { list.add!(name: "Marcus Tan", mobile: "91234567") }
      assert_equal 1, InviteList.new(coach, now: now + 89.days).call[:students].size
      assert_empty InviteList.new(coach, now: now + 90.days).call[:students]
      assert_equal 1, InvitedStudent.clear_old!(now: now + 90.days)
    end

    test "a student who joins goes off this coach's Invite list, known by their mobile number" do
      users(:lisa).update!(whatsapp_number: "+6587652210")
      daniels, meis = [ coach, coach_profiles(:mei) ].map { InviteList.new(_1, now: now) }
      travel_to(now) do
        daniels.add!(name: "Chloe's mum", mobile: "8765 2210")
        daniels.add!(name: "Wei Chua", mobile: "9123 4567")
        meis.add!(name: "Lisa", mobile: "8765 2210")
        CoachStudent.join!(coach, payer: users(:lisa), learner: learners(:chloe), on: now.to_date)
      end

      assert_equal [ "Wei Chua" ], daniels.call[:students].map { _1[:name] }
      assert_equal [ "Lisa" ], meis.call[:students].map { _1[:name] }
    end

    test "finding a student: by the student's or the parent's name, a parent shown with the child" do
      CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
      CoachStudent.create!(coach_profile: coach, payer: users(:marcus), learner: learners(:marcus), joined_on: Date.new(2026, 9, 1))
      found = StudentSearch.new(coach, query: "chloe", now: now).call[:students]
      assert_equal [ { learner_id: learners(:chloe).id, payer_id: users(:lisa).id, name: "Lisa Moh", learner_name: "Chloe",
                       learner_age: "9 this year", line: "Parent of Chloe", for_child: true } ], found
      assert_equal [ "9 this year", nil ], StudentSearch.new(coach, query: "", now: now).call[:students].map { _1[:learner_age] }
      assert_equal [ "Lisa Moh", "Marcus Tan" ], StudentSearch.new(coach, query: "").call[:students].map { _1[:name] }
      assert_equal [ "Marcus Tan" ], StudentSearch.new(coach, query: "MARC").call[:students].map { _1[:name] }
    end

    test "a lesson the student cancelled a moment ago can't be changed, and says why" do
      edit = Lessons::EditDetails.new(coach, lessons(:james_wong_cancelled), ActionController::Parameters.new(title: "Serve"), now: now)
      assert_equal "This lesson is already cancelled.", assert_raises(::Requests::Refused) { edit.call }.message
    end

    test "editing one lesson's title, notes, place and who books the court" do
      lesson = lessons(:marcus_today)
      params = ActionController::Parameters.new(title: "Serve practice", note_for_student: "Bring water.", private_note: "",
                                                location_name: "Kallang Tennis Centre", court_booker: "coach")
      Lessons::EditDetails.new(coach, lesson, params, now: now).call
      lesson.reload
      # An emptied note is kept as "", so the lesson doesn't show the previous lesson's note again.
      assert_equal [ "Serve practice", "Bring water.", "", "Kallang Tennis Centre", "coach" ],
                   [ lesson.title, lesson.coach_note_for_student, lesson.coach_private_note, lesson.location_name, lesson.court_booker ]
    end

    test "whoever pays for a booked lesson is told once where it is now, and not when the place stays or nobody has accepted" do
      told = -> { Notification.where(kind: "lesson_place_changed").order(:created_at).to_a }
      edit = ->(lesson, **params) { Lessons::EditDetails.new(coach, lesson, ActionController::Parameters.new(params), now: now).call }
      lesson = lessons(:marcus_today)
      edit.(lesson, title: "Serve", location_name: lesson.location_name)
      assert_empty told.call, "the same place sent again"

      edit.(lesson, location_name: "Kallang Tennis Centre", location_detail: "Court 3")
      notice = told.call.sole
      assert_equal [ users(:marcus), lesson, "Kallang Tennis Centre", "Court 3" ],
                   [ notice.user, notice.lesson, *notice.data.values_at("location_name", "location_detail") ]

      changed = edit.(lessons(:chloe_dec_19), location_name: "Kallang Tennis Centre", scope: "all_later")
      assert_operator changed.size, :>, 1
      assert_equal [ [ users(:lisa), changed.size ] ], (told.call - [ notice ]).map { [ _1.user, _1.data["lessons"] ] }

      link = create_confirmed(learner: :marcus, starts_at: t("2026-12-20 07:00"), ends_at: t("2026-12-20 08:00"), status: "waiting_for_student")
      assert_no_difference(-> { told.call.size }) { edit.(link, location_name: "Kallang Tennis Centre") }
    end

    test "editing all later lessons of a series changes them and the series; a lesson that has ended can't be changed" do
      params = ActionController::Parameters.new(title: "Chloe's serve", scope: "all_later")
      changed = Lessons::EditDetails.new(coach, lessons(:chloe_dec_19), params, now: now).call
      assert_includes changed, lessons(:chloe_jan_2)
      assert_not_includes changed, lessons(:chloe_today)
      assert_equal "Chloe's serve", lessons(:chloe_jan_2).reload.title
      assert_equal "Chloe's serve", recurring_series(:chloe_saturdays).reload.title
      assert_equal "Chloe's backhand", lessons(:chloe_today).reload.title

      ended = Lessons::EditDetails.new(coach, lessons(:priya_done), ActionController::Parameters.new(title: "x"), now: now)
      assert_equal "not_editable", refusal_code { ended.call }
      one_off = Lessons::EditDetails.new(coach, lessons(:marcus_today), ActionController::Parameters.new(scope: "all_later"), now: now)
      assert_equal "invalid_scope", refusal_code { one_off.call }
    end
  end
end
