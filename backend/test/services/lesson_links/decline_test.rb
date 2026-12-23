require "test_helper"

# The student declines a lesson link (spec, "A lesson the coach sends, 11 Dec 2026"), and what its page
# and the coach then see. Sat 12 Dec 2026, 8:45 am; Daniel sent Lisa a lesson for Chloe on Wed 16 Dec.
module LessonLinks
  class DeclineTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    setup do
      CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
      CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    end

    def make_link(**overrides)
      params = ActionController::Parameters.new({
        student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id },
        starts_at: "2026-12-16T17:00:00+08:00", duration_minutes: 60, repeats: false,
        place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student", title: "Chloe's serve"
      }.merge(overrides))
      travel_to(now) { Create.new(coach, params, now: now).call }
    end

    def decline(link, user, at: now) = travel_to(at) { Decline.new(link, user, now: at).call }
    def confirm(link, user) = Confirm.new(link, user, now: now).call
    def page(link, user) = Page.new(link.reload, user, now: now)
    def told = Notification.where(user: users(:daniel), kind: "link_declined")

    def refusal_code
      yield
      nil
    rescue Requests::Refused => e
      e.code
    end

    def tom = @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])

    test "Lisa declines: the link closes, nothing is charged, no penalty point, and Daniel is told once" do
      link = make_link
      # A minute after the link was made: two events of the same instant have no order of their own.
      decline(link, users(:lisa), at: now + 1.minute)

      lesson = link.lesson.reload
      assert_equal "cancelled", lesson.status
      assert_equal [ "link_declined", false, users(:lisa) ], [ lesson.cancellation.reason, lesson.cancellation.charged?, lesson.cancellation.cancelled_by ]
      assert_empty PenaltyPoint.where(coach_profile: coach)
      assert_empty lesson.card_payments
      assert_nil link.reload.claimed_by
      note = told.sole
      assert_equal lesson, note.lesson
      assert_equal "Lisa declined the lesson on Wed 16 Dec, 5:00 pm.", note.data["line"]
      assert_equal [ "Chloe", "Lisa Moh" ], note.data.values_at("learner_name", "payer_name")
      assert_equal [ "made", "declined" ], LessonEvent.for(lesson).in_order.map(&:kind)
      assert_equal users(:lisa), LessonEvent.for(lesson).find_by(kind: "declined").user
      assert_equal "Student declined the lesson link", Admin::LessonTimeline.new(lesson).rows.last.what
      assert_equal "You declined this lesson on Sat 12 Dec. Nothing is charged.",
                   Student::LessonPage.new(lesson, users(:lisa), now: now).intro
    end

    test "the page reads as declined to Lisa, to Daniel, and as closed to anyone else" do
      link = make_link
      decline(link, users(:lisa))

      lisa = page(link, users(:lisa))
      assert_equal [ :declined, "You declined this lesson", "Nothing is charged. If another time suits you better, message Daniel." ],
                   [ lisa.state, lisa.title, lisa.intro ]
      assert_equal "Message Daniel", lisa.message_label
      daniel = page(link, users(:daniel))
      assert_equal [ "Lisa declined this lesson", "You can send a new lesson for another time." ], [ daniel.title, daniel.intro ]
      assert_equal [ :declined, "This link has closed" ], [ page(link, nil).state, page(link, nil).title ]
    end

    test "a weekly lesson is declined whole, and Daniel is told once" do
      link = make_link(starts_at: "2026-12-17T09:00:00+08:00", repeats: true)
      decline(link, users(:lisa))

      series = link.recurring_series.reload
      assert_equal "cancelled", series.status
      assert series.lessons.all? { _1.status == "cancelled" && _1.cancellation.reason == "link_declined" }
      note = told.sole
      assert_equal [ series, nil ], [ note.recurring_series, note.lesson ]
      assert_equal "Lisa declined the weekly lesson, Thursdays at 9:00 am.", note.data["line"]
      assert_equal "You declined this weekly lesson", page(link, users(:lisa)).title
    end

    test "only the account that may accept it may decline it" do
      link = make_link
      assert_equal "link_other_account", refusal_code { decline(link, users(:marcus)) }
      assert_equal "link_own", refusal_code { decline(link, users(:daniel)) }
      assert_equal "waiting_for_student", link.lesson.reload.status
      assert_empty told
    end

    test "a new student's link: anyone signed in may decline it, as anyone may claim it; once claimed, only the claimer" do
      open_link = make_link(student: { new: true })
      decline(open_link, tom)
      assert_equal "link_declined", open_link.lesson.reload.cancellation.reason

      claimed = make_link(student: { new: true }, starts_at: "2026-12-18T17:00:00+08:00")
      claimed.update!(claimed_by: tom, claimed_at: now)
      assert_equal "link_other_account", refusal_code { decline(claimed, users(:marcus)) }
    end

    test "declining twice is refused and Daniel is told only once" do
      link = make_link
      decline(link, users(:lisa))
      assert_equal "link_closed", refusal_code { decline(link, users(:lisa)) }
      assert_equal 1, told.count
    end

    test "a link confirmed, withdrawn, taken or ended can't be declined" do
      confirmed = make_link
      confirm(confirmed, users(:lisa))
      assert_equal "link_closed", refusal_code { decline(confirmed, users(:lisa)) }

      withdrawn = make_link(starts_at: "2026-12-18T17:00:00+08:00")
      travel_to(now) { Lessons::CancelByCoach.new(coach, withdrawn.lesson, reason: nil, scope: "this_lesson", now: now).call }
      assert_equal "link_closed", refusal_code { decline(withdrawn, users(:lisa)) }

      taken = make_link(starts_at: "2026-12-19T17:00:00+08:00")
      travel_to(now) { CoachLock.with(coach) { Close.call(taken.lesson, kind: "another_booking_accepted", now: now) } }
      assert_equal "link_closed", refusal_code { decline(taken, users(:lisa)) }

      ended = make_link(starts_at: "2026-12-20T17:00:00+08:00")
      assert_equal "link_closed", refusal_code { decline(ended, users(:lisa), at: t("2026-12-20 18:00")) }
      assert_empty told
    end

    test "a declined link can't be accepted afterwards" do
      link = make_link
      decline(link, users(:lisa))
      assert_equal "link_closed", refusal_code { confirm(link, users(:lisa)) }
      assert_not Notification.exists?(kind: "link_confirmed")
    end

    # Both at once: whichever gets the coach's lock first wins, and the other is refused.
    def first_in_lock(&other)
      original = CoachLock.method(:with)
      went = false
      lambda do |coach, &block|
        unless went
          went = true
          other.call
        end
        original.call(coach, &block)
      end
    end

    test "accepting while a decline waits for the lock: the lesson is booked and Daniel isn't told it was declined" do
      link = make_link
      code = CoachLock.stub(:with, first_in_lock { confirm(link, users(:lisa)) }) { refusal_code { decline(link, users(:lisa)) } }
      assert_equal "link_closed", code
      assert_equal "confirmed", link.lesson.reload.status
      assert_empty told
    end

    test "declining while an accept waits for the lock: the link is declined and nothing is booked" do
      link = make_link
      code = CoachLock.stub(:with, first_in_lock { decline(link, users(:lisa)) }) { refusal_code { confirm(link, users(:lisa)) } }
      assert_equal "link_closed", code
      assert_equal "cancelled", link.lesson.reload.status
      assert_not Notification.exists?(kind: "link_confirmed")
      assert_equal 1, told.count
    end
  end
end
