require "test_helper"

# A payment waits for the student's bank and its lesson is moved, or comes to cost more: the time to approve by, or the
# amount, that they were told isn't so any more (spec, "Approving a payment with the bank").
class ApproveByChangedTest < ActiveJob::TestCase
  def sarah = users(:sarah_koh)
  def now = t("2026-12-12 08:45")

  setup do
    travel_to(now - 1.hour) { give_card(sarah) }
    @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
  end

  def run_at(time) = travel_to(time) { CardHoldsJob.perform_now }
  def move(starts_at) = @lesson.reload.move_to!(starts_at, starts_at + 1.hour)
  def notices = Notification.where(user: sarah, lesson: @lesson, kind: "lesson_needs_approval").order(:created_at)
  def told = notices.map { [ _1.data["approve_by"], _1.data["amount_cents"] ] }

  def waiting_for_bank
    with_payments do |fake|
      fake.needs_action = true
      2.times { |n| run_at(now + (n * 5).minutes) }
      assert_equal [ [ "2026-12-14T10:00:00+08:00", 8000 ] ], told
      yield fake
    end
  end

  test "moved to next month: told of the new time once it is near, and the push, the email, the lesson's page and Home all say it" do
    waiting_for_bank do
      move(t("2027-01-12 10:00"))
      run_at(now + 1.hour)
      assert_equal 1, told.size, "nothing has to be approved for it yet"

      near = t("2027-01-07 10:00")
      3.times { |n| run_at(near + (n * 5).minutes) }
      assert_equal [ [ "2027-01-11T10:00:00+08:00", 8000 ] ], told.drop(1)

      by = "Approve it by Mon 11 Jan, 10:00 am, or the lesson is cancelled."
      travel_to(near + 1.hour) do
        notice = notices.last
        assert_equal [ "Approve the payment for your lesson on Tue 12 Jan",
                       "Your bank wants you to approve S$80 for your lesson with Daniel on Tue 12 Jan, 10:00 am. #{by}" ], [ notice.title, notice.body ]
        said = [ Push::Words.new(notice).message.body, Emails::Urgent.message(notice).lines.join(" "),
                 Student::LessonPage.new(@lesson.reload, sarah, now: Time.current).approve_line,
                 Student::Home.new(sarah, now: Time.current).to_approve.sole.home_line ]
        said.each { assert_includes _1, by }
      end

      run_at(t("2027-01-11 10:05"))
      assert_equal [ "cancelled", 2 ], [ @lesson.reload.status, told.size ]
    end
  end

  test "moved twice: told once for each new time; moved and back before they are told: nothing" do
    waiting_for_bank do
      move(t("2026-12-17 10:00"))
      move(t("2026-12-15 10:00"))
      run_at(now + 1.hour)
      assert_equal 1, told.size

      move(t("2026-12-17 10:00"))
      2.times { |n| run_at(now + 2.hours + n.minutes) }
      move(t("2026-12-15 10:00"))
      2.times { |n| run_at(now + 3.hours + n.minutes) }
      assert_equal %w[2026-12-16T10:00:00+08:00 2026-12-14T10:00:00+08:00], told.drop(1).map(&:first)
    end
  end

  test "dearer while it waits: told the new amount once, which is what they approve; cheaper: nothing more is said" do
    waiting_for_bank do |fake|
      @lesson.update!(surcharge_cents: 1500)
      2.times { |n| run_at(now + 1.hour + n.minutes) }
      assert_equal [ [ "2026-12-14T10:00:00+08:00", 9500 ] ], told.drop(1)
      assert_includes notices.last.body, "Your bank wants you to approve S$95 for your lesson"

      @lesson.update!(surcharge_cents: 500)
      run_at(now + 2.hours)
      assert_equal 2, told.size

      # The payment for the old amount is let go and one for what the lesson costs now is asked: never both.
      travel_to(now + 3.hours) do
        approval = Payments::Approval.new(@lesson.reload, sarah, now: Time.current)
        fake.approve(approval.start[:intent_id])
        approval.finish(@lesson.card_payments.open.sole.intent_id)
      end
      assert_equal [ [ "held", 8500 ], [ "released", 8000 ] ], @lesson.card_payments.pluck(:status, :amount_cents).sort
      run_at(now + 4.hours)
      assert_equal 2, told.size
    end
  end

  test "a new card and a new time together: one notice" do
    waiting_for_bank do
      travel_to(now + 1.hour) do
        sarah.payment_cards.active.update_all(status: "replaced", replaced_at: Time.current)
        give_card(sarah)
        move(t("2026-12-17 10:00"))
      end
      2.times { |n| run_at(now + 2.hours + n.minutes) }
      assert_equal [ [ "2026-12-16T10:00:00+08:00", 8000 ] ], told.drop(1)
    end
  end

  test "approved before the lesson moved: nothing to tell" do
    waiting_for_bank do |fake|
      fake.approve(@lesson.card_payments.sole.intent_id)
      move(t("2026-12-17 10:00"))
      run_at(now + 1.hour)
      assert_equal [ 1, "held" ], [ told.size, @lesson.card_payments.sole.status ]
    end
  end
end
