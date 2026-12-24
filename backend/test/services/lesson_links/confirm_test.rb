require "test_helper"

# The student confirms a lesson link (spec, "Payment links", "New students"; answers of 7 Dec 2026),
# and what the link page shows in each state.
module LessonLinks
  class ConfirmTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    setup do
      CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
      CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    end

    def make_link(**overrides)
      params = ActionController::Parameters.new({
        student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id },
        starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
        place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student",
        title: "Chloe's serve", note_for_student: "Bring water."
      }.merge(overrides))
      Create.new(coach, params, now: now).call
    end

    def confirm(link, user, **inputs) = Confirm.new(link, user, now: now, **inputs).call
    def page(link, user, at: now) = Page.new(link.reload, user, now: at)

    def refusal_code
      yield
      nil
    rescue Requests::Refused => e
      e.code
    end

    def tom = @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])

    # Seen on the test site, 21 Dec 2026: a coach on his own Students list sent himself a lesson. It sat
    # under his "Waiting for you", and opened as his own link with nothing to press.
    test "a coach is never their own student: no link to themselves, and none waits for them" do
      own = Learner.create!(name: "Daniel Reyes", user: users(:daniel))
      CoachStudent.create!(coach_profile: coach, payer: users(:daniel), learner: own, joined_on: Date.new(2026, 9, 1))
      assert_equal "link_student", refusal_code { make_link(student: { learner_id: own.id, payer_id: users(:daniel).id }) }

      # One made before the rule.
      link = make_link
      link.lesson.update_columns(payer_id: users(:daniel).id, learner_id: own.id)
      assert_not Page.for_user?(link, link.lesson, users(:daniel))
      assert_equal :yours, page(link, users(:daniel)).state
      assert_empty Student::Agenda.new(users(:daniel), now: now).open_links
    end

    test "Lisa confirms Chloe's lesson: it is booked, a request for the time is declined and Daniel is told" do
      link = make_link
      request = create_request(learner: :marcus, starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"))
      assert_equal :confirmed, confirm(link, users(:lisa)).status

      lesson = link.lesson.reload
      assert_equal "confirmed", lesson.status
      assert_equal users(:lisa), link.reload.claimed_by
      assert_equal "declined", request.reload.status
      note = Notification.find_by!(user: users(:daniel), kind: "link_confirmed")
      assert_equal [ "Chloe", "Lisa Moh" ], note.data.values_at("learner_name", "payer_name")
      assert_equal 1, CoachStudent.where(coach_profile: coach, payer: users(:lisa)).count
    end

    test "only the account the link is for can confirm it" do
      link = make_link
      assert_equal "link_other_account", refusal_code { confirm(link, users(:marcus)) }
      assert_equal :other_account, page(link, users(:marcus)).state
      assert_equal :waiting, page(link, nil).state
      assert_equal "waiting_for_student", link.lesson.reload.status
    end

    test "the court or meeting point is read by those the link is for, and nobody else" do
      link = make_link
      link.lesson.update!(location_detail: "Court 3")
      place = ->(user) { page(link, user).rows.assoc("Place")&.last }
      assert_equal [ "Condo court, East Coast · Court 3" ] * 2, [ users(:lisa), users(:daniel) ].map(&place)
      assert_equal [ "Condo court, East Coast", nil ], [ nil, users(:marcus) ].map(&place)

      confirm(link, users(:lisa))
      assert_equal "Condo court, East Coast · Court 3", place.(users(:lisa))
      assert_equal [ "Condo court, East Coast" ] * 2, [ nil, users(:marcus) ].map(&place)
    end

    test "a new student claims the link with their name and joins Daniel's students" do
      link = make_link(student: { new: true })
      assert_equal "link_name", refusal_code { confirm(link, tom) }
      confirm(link, tom, learner_name: "Tom Lee")

      lesson = link.lesson.reload
      assert_equal [ tom, "Tom Lee", tom ], [ lesson.payer, lesson.learner.name, lesson.learner.user ]
      assert_equal tom, link.reload.claimed_by
      assert CoachStudent.exists?(coach_profile: coach, payer: tom, learner: lesson.learner)
      assert_equal :confirmed, page(link, tom).state
      assert_equal :booked, page(link, users(:marcus)).state
      assert_equal :booked, page(link, nil).state
    end

    test "the coach can't confirm their own link and sees what the student will see" do
      link = make_link(student: { new: true })
      assert_equal "link_own", refusal_code { confirm(link, users(:daniel), learner_name: "Daniel Reyes") }
      assert_equal "waiting_for_student", link.lesson.reload.status
      assert_nil link.reload.claimed_by
      assert_not CoachStudent.exists?(coach_profile: coach, payer: users(:daniel))
      assert_equal [ :yours, "Your lesson link" ], [ page(link, users(:daniel)).state, page(link, users(:daniel)).title ]
      assert_equal :waiting, page(link, tom).state, "anyone else can still claim it"
    end

    test "a student who already learns under their account keeps that learner" do
      link = make_link(student: { new: true })
      confirm(link, users(:priya), learner_name: "Priya")
      assert_equal learners(:priya), link.lesson.reload.learner
    end

    test "a link for a child: the parent names the child and pays" do
      link = make_link(student: { new: true, for_child: true })
      page = page(link, tom)
      assert page.needs_name?
      assert_equal "Your child's name", page.name_label
      assert page.needs_birth_year?
      assert_equal (2009..2026).to_a.reverse, page.birth_years
      # A new child is added with a birth year (spec, "Parents and children", 9 Dec 2026).
      assert_equal "child_birth_year", refusal_code { confirm(link, tom, learner_name: "Mia Lee") }
      assert_equal "child_birth_year", refusal_code { confirm(link, tom, learner_name: "Mia Lee", birth_year: "2008") }
      confirm(link, tom, learner_name: "Mia Lee", birth_year: "2018")

      learner = link.lesson.reload.learner
      assert_equal [ "Mia Lee", nil, 2018 ], [ learner.name, learner.user, learner.birth_year ]
      assert_not page(link, tom).needs_birth_year?
      assert GuardianLink.exists?(parent: tom, learner: learner)
      assert_includes page(link, tom).rows, [ "For", "Mia Lee" ]
    end

    test "a link for a child the parent already has books that child, not a second one of the name" do
      ParentLinks.accept(ParentLinks.create(users(:lisa), learners(:chloe), now: now), tom, now: now)
      link = make_link(student: { new: true, for_child: true })
      confirm(link, users(:lisa), learner_name: "chloe", birth_year: "2017")
      assert_equal learners(:chloe), link.lesson.reload.learner
      assert_equal [ "Chloe" ], Children.of(users(:lisa)).map(&:name)
      assert_includes Family.lessons(tom), link.lesson

      # Tom paid for a lesson, then Lisa removed him: he can't book for Chloe this way either.
      create_confirmed(learner: :chloe, starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"), payer: tom)
      ParentLinks.remove(users(:lisa), learners(:chloe), tom.id)
      link = make_link(starts_at: "2026-12-18T08:00:00+08:00", student: { new: true, for_child: true })
      assert_equal "not_parent", refusal_code { confirm(link, tom, learner_name: "Chloe", birth_year: "2017") }
      assert_equal [ "waiting_for_student", nil ], [ link.lesson.reload.status, link.reload.claimed_by ]
    end

    test "a removed parent can't be sent a lesson for the child, nor accept one sent before" do
      ParentLinks.accept(ParentLinks.create(users(:lisa), learners(:chloe), now: now), tom, now: now)
      CoachStudent.create!(coach_profile: coach_profiles(:daniel), payer: tom, learner: learners(:chloe), joined_on: Date.new(2026, 12, 1))
      his = { learner_id: learners(:chloe).id, payer_id: tom.id }
      link = make_link(student: his)
      ParentLinks.remove(users(:lisa), learners(:chloe), tom.id, now: now)

      error = assert_raises(Requests::Refused) { confirm(link, tom) }
      assert_equal [ "not_parent", Copy.not_parent("Chloe") ], [ error.code, error.message ]
      assert_equal "waiting_for_student", link.lesson.reload.status
      error = assert_raises(Requests::Refused) { make_link(starts_at: "2026-12-18T08:00:00+08:00", student: his) }
      assert_equal [ "not_parent", "Tom can't book for Chloe any more. Choose another of Chloe's parents." ], [ error.code, error.message ]

      # New lesson lists Lisa for Chloe and not him; the package form still lists him.
      listed = ->(**given) { Coach::StudentSearch.new(coach_profiles(:daniel), query: "chloe", now: now, **given).call[:students].map { _1[:name] } }
      assert_equal [ "Lisa Moh" ], listed.(for_lesson: true)
      assert_equal [ "Lisa Moh", "Tom Lee" ], listed.()
    end

    test "a link that leaves the place to the student needs it" do
      link = make_link(place_chosen_by: "student", location_name: "")
      assert page(link, users(:lisa)).needs_place?
      assert_equal "link_place_needed", refusal_code { confirm(link, users(:lisa)) }
      confirm(link, users(:lisa), location_name: "Bishan ActiveSG courts")
      assert_equal "Bishan ActiveSG courts", link.lesson.reload.location_name
    end

    test "a series link becomes an active series with its weeks confirmed" do
      link = make_link(starts_at: "2026-12-17T09:00:00+08:00", repeats: true, student: { new: true })
      result = confirm(link, tom, learner_name: "Tom Lee")
      series = link.recurring_series.reload
      assert_equal [ "active", tom ], [ series.status, series.payer ]
      assert series.lessons.where("starts_at > ?", now).all? { _1.status == "confirmed" && _1.payer == tom }
      assert_kind_of Array, result.skipped_dates
      assert_equal "Your weekly lesson is booked", page(link, tom).title
      assert_equal "Thursdays at 9:00 am, from Thu 17 Dec", page(link, tom).when_line
    end

    test "a series link confirmed after a weekly class was made for later runs until the week before the class" do
      link = make_link(starts_at: "2026-12-17T09:00:00+08:00", repeats: true, student: { new: true })
      form = { starts_at: "2027-03-11T09:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre",
               capacity: 2, min_students: 2, rates: [ { students: 2, hourly_rate_cents: 6000 } ] }
      GroupClasses::Create.new(coach, ActionController::Parameters.new(form), now: now).call
      assert_nil link.reload.closed_reason   # none of its lessons is at a week of the class made so far

      result = confirm(link, tom, learner_name: "Tom Lee")
      series = link.recurring_series.reload
      assert_equal [ :confirmed, "active", Date.new(2027, 3, 4) ], [ result.status, series.status, series.ends_on ]
      assert_equal [ t("2027-03-04 09:00"), t("2027-03-11 09:00") ], [ result.ending.last_at, result.ending.class_from ]
      # 17 Dec to 4 Mar is 12 Thursdays; 24 Dec is in Daniel's holiday.
      assert_equal "Thursdays at 9:00 am, from Thu 17 Dec to Thu 4 Mar, 11 lessons", page(link, tom).when_line
      assert_equal "It stops there because Daniel's weekly class Tennis group class has this time from Thu 11 Mar.", page(link, tom).ends_line
    end

    test "a time taken meanwhile closes the link as taken and tells Daniel" do
      link = make_link
      create_confirmed(learner: :marcus, starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"))
      assert_equal :taken, confirm(link, users(:lisa)).status

      assert_equal [ "cancelled", "taken" ], [ link.lesson.reload.status, link.reload.closed_reason ]
      assert Notification.exists?(user: users(:daniel), kind: "link_taken", lesson: link.lesson)
      taken = page(link, users(:lisa))
      assert_equal [ :taken, "This time has been taken" ], [ taken.state, taken.title ]
      assert_equal "https://hicoach.app/daniel-reyes", taken.booking_page_url
    end

    test "a link past its lesson's end can't be confirmed and reads as closed" do
      link = make_link
      later = t("2026-12-16 09:00")
      assert_equal "link_closed", refusal_code { Confirm.new(link, users(:lisa), now: later).call }
      assert_equal :expired, page(link, users(:lisa), at: later).state
      Expire.new(now: later).call
      assert_equal :expired, page(link, users(:lisa), at: later).state
    end

    test "a link the coach withdrew reads as cancelled" do
      link = make_link
      Lessons::CancelByCoach.new(coach, link.lesson, reason: nil, scope: "this_lesson", now: now).call
      cancelled = page(link, users(:lisa))
      assert_equal [ :cancelled, "Daniel cancelled this lesson" ], [ cancelled.state, cancelled.title ]
    end

    test "the page's lines for an open link" do
      page = page(make_link, users(:lisa))
      assert_equal "Chloe's serve with Daniel Reyes", page.title
      assert_equal [ [ "When", "Wed 16 Dec, 8:00 am" ], [ "Length", "1 h" ], [ "Place", "Condo court, East Coast" ],
                     [ "Court", "You book it" ], [ "For", "Chloe" ], [ "Price", "S$80" ] ], page.rows
      assert_equal "Accept", page.confirm_button
      assert_not page.needs_name?
    end
  end
end
