require "test_helper"

# Staff changing the fee (spec, "Changing the fee"): who may, the limits, the 14 days, one change at a time,
# calling one off, and that every coach is told once.
class Fees::ChangeTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup { travel_to(t("2026-12-22 10:00")) }

  TYPED = { percent: "5", flat: "2", package_flat: "1.00", package_hour: "0.75", starts_on: "2027-01-05" }.freeze

  # A member of staff who approves payouts.
  def sam
    @sam ||= User.create!(email: "sam@hicoach.app", name: "Sam Staff").tap do
      StaffMember.create!(email: _1.email, user: _1, approves_payouts: true)
    end
  end

  # On staff, not named to approve payouts.
  def joy
    @joy ||= User.create!(email: "joy@hicoach.app", name: "Joy Staff").tap { StaffMember.create!(email: _1.email, user: _1) }
  end

  def enter(staff: sam, **typed) = Fees::Change.enter!(staff: staff, **TYPED.merge(typed))
  def refusal(...) = assert_raises(Admin::Refused) { enter(...) }.message
  def numbers(fee) = [ fee.percent_hundredths, fee.flat_cents, fee.package_flat_cents, fee.package_hour_cents ]

  test "the fee HiCoach started with is in force until a change starts" do
    assert_equal [ 360, 100, 50, 50 ], numbers(Fees.now)
    assert Fees.now.first?
    assert_nil Fees.coming
  end

  test "the first fee is one row however often it is asked for, and it is the fee of a v1 lesson from years back" do
    assert_no_difference -> { Fee.count } do
      2.times { Fees.first }
    end
    assert_equal [ 1, true ], [ Fee.count, Fees.at(t("2019-03-01 09:00")).first? ]
  end

  test "an approver enters a change: it is logged with who and when, starts at midnight in Singapore, and is not in force before" do
    fee = enter
    assert_equal [ 500, 200, 100, 75 ], numbers(fee)
    assert_equal [ sam, t("2026-12-22 10:00"), t("2027-01-05 00:00") ], [ fee.entered_by, fee.created_at, fee.starts_at ]
    assert_equal fee, Fees.coming
    assert Fees.now.first?
    travel_to t("2027-01-04 23:59")
    assert Fees.now.first?
    travel_to t("2027-01-05 00:00")
    assert_equal fee, Fees.now
    assert_nil Fees.coming
  end

  test "the percentage reads up to 2 decimal places" do
    assert_equal 365, enter(percent: "3.65").percent_hundredths
    Fee.where.not(entered_by_id: nil).delete_all
    assert_equal 400, enter(percent: " 4 ").percent_hundredths
    Fee.where.not(entered_by_id: nil).delete_all
    assert_equal [ 0, 0, 0, 0 ], numbers(enter(percent: "0", flat: "0", package_flat: "0", package_hour: "0"))
  end

  test "staff who don't approve payouts are refused, and so is someone not on staff" do
    assert_equal "Only staff named to approve payouts can change the fee.", refusal(staff: joy)
    assert_equal "Only staff named to approve payouts can change the fee.", refusal(staff: users(:daniel))
    fee = enter
    assert_equal "Only staff named to approve payouts can change the fee.",
                 assert_raises(Admin::Refused) { Fees::Change.cancel!(fee, staff: joy) }.message
    assert_equal [ 2, false ], [ Fee.count, fee.reload.cancelled? ]
  end

  test "the start day is at least 14 days ahead in Singapore time" do
    assert_equal "The start day is Tue 5 Jan 2027 or later: 14 days from today.", refusal(starts_on: "2027-01-04")
    assert_equal "The start day is Tue 5 Jan 2027 or later: 14 days from today.", refusal(starts_on: "2026-12-01")
    assert_equal "Pick the start day again.", refusal(starts_on: "5 Jan")
    assert_equal "Pick the start day again.", refusal(starts_on: "2027-02-30")
    assert_equal "Pick the start day again.", refusal(starts_on: nil)
    # 11:30 pm on the 22nd in Singapore is still the 22nd, whatever day it is elsewhere.
    travel_to t("2026-12-22 23:30")
    assert_equal Date.new(2027, 1, 5), Fees::Change.earliest_day
    assert enter(starts_on: "2027-01-05")
    assert_equal 1, Fee.where.not(entered_by_id: nil).count
  end

  test "a percentage over 20%, an amount over S$10 and anything that isn't a number are refused" do
    percentage = "The percentage is from 0 to 20, with up to 2 decimal places, like 3.6."
    assert_equal percentage, refusal(percent: "20.01")
    assert_equal percentage, refusal(percent: "-1")
    assert_equal percentage, refusal(percent: "3.655")
    assert_equal percentage, refusal(percent: "five")
    assert_equal percentage, refusal(percent: nil)
    assert_equal "The amount for each payment is in dollars from 0 to 10, like 1 or 0.50.", refusal(flat: "10.01")
    assert_equal "The amount for each payment is in dollars from 0 to 10, like 1 or 0.50.", refusal(flat: "1.505")
    assert_equal "The amount for a package is in dollars from 0 to 10, like 1 or 0.50.", refusal(package_flat: "11")
    assert_equal "The amount for each hour of a package is in dollars from 0 to 10, like 1 or 0.50.", refusal(package_hour: "S$1")
    assert_equal 1, Fee.count
    assert_equal [ 2_000, 1_000, 1_000, 1_000 ], numbers(enter(percent: "20", flat: "10", package_flat: "10.00", package_hour: "10"))
  end

  test "S$1.50 can be typed as 1.5 and 4% as 4 or 4.0" do
    assert_equal [ 400, 150, 5, 0 ], numbers(enter(percent: "4.0", flat: "1.5", package_flat: " 0.05 ", package_hour: "0"))
  end

  test "the fee already in force is not a change" do
    assert_equal "Those four numbers are the fee already.", refusal(percent: "3.6", flat: "1", package_flat: "0.50", package_hour: "0.50")
  end

  test "only one change can be coming: a second is refused until the first starts or is cancelled" do
    first = enter
    assert_equal "A change is already coming. Cancel it before you enter another.", refusal(percent: "6", starts_on: "2027-02-01")
    Fees::Change.cancel!(first, staff: sam)
    second = enter(percent: "6", starts_on: "2027-02-01")
    travel_to t("2027-02-01 09:00")
    assert_equal second, Fees.now
    assert enter(percent: "4", starts_on: "2027-03-01")
  end

  test "two staff enter a change at the same moment: the second is refused, and only the first is coming" do
    in_force = Fees.now
    first = nil
    # The first is saved once the second has been checked and before it is saved.
    meanwhile = lambda do
      unless first
        first = :entering
        first = enter
      end
      in_force
    end
    Fees.stub(:now, meanwhile) do
      assert_equal "A change is already coming. Cancel it before you enter another.", refusal(percent: "6", starts_on: "2027-02-01")
    end
    assert_equal [ first ], Fee.where(starts_at: Time.current..).to_a
  end

  test "a cancelled change stays in the log with who cancelled it, never starts, and can't be cancelled twice" do
    fee = enter
    travel_to t("2027-01-04 22:59")
    Fees::Change.cancel!(fee, staff: sam)
    assert_equal [ sam, t("2027-01-04 22:59"), [ 500, 200, 100, 75 ] ], [ fee.reload.cancelled_by, fee.cancelled_at, numbers(fee) ]
    assert_nil Fees.coming
    assert_equal "That change is already cancelled.", assert_raises(Admin::Refused) { Fees::Change.cancel!(fee, staff: sam) }.message
    travel_to t("2027-01-06 09:00")
    assert Fees.now.first?
  end

  test "a change can't be cancelled in its last hour, or once it has started" do
    fee = enter
    travel_to t("2027-01-04 23:00")
    assert_equal "That change starts within the hour, so it can't be cancelled. Enter a new change after it starts.",
                 assert_raises(Admin::Refused) { Fees::Change.cancel!(fee, staff: sam) }.message
    travel_to t("2027-01-05 00:00")
    assert_equal "That fee has started, so it can't be cancelled. Enter a new change.",
                 assert_raises(Admin::Refused) { Fees::Change.cancel!(fee, staff: sam) }.message
    assert_equal "That fee has started, so it can't be cancelled. Enter a new change.",
                 assert_raises(Admin::Refused) { Fees::Change.cancel!(Fees.first, staff: sam) }.message
    assert_equal fee, Fees.now
  end

  test "a fee's numbers and start can't be changed once it is saved" do
    fee = enter
    assert_raises(ActiveRecord::ReadonlyAttributeError) { fee.update!(percent_hundredths: 100) }
    assert_raises(ActiveRecord::ReadonlyAttributeError) { fee.update!(starts_at: t("2026-12-23 00:00")) }
    assert_equal [ 500, t("2027-01-05 00:00") ], [ fee.reload.percent_hundredths, fee.starts_at ]
  end

  # --- telling coaches ---

  def notices(kind) = Notification.where(kind: kind)
  def emails = ActionMailer::Base.deliveries

  # Enters the change and runs what it queued: the telling, the pushes and the emails.
  def enter_and_tell(**typed)
    fee = nil
    perform_enqueued_jobs { fee = enter(**typed) }
    fee
  end

  test "every coach gets a notice in the app and an email on the day the change is entered" do
    fee = enter_and_tell
    assert_equal User.where(id: CoachProfile.select(:user_id)).order(:id).ids, notices("fee_change").order(:user_id).pluck(:user_id)
    notice = notices("fee_change").find_by!(user: users(:daniel))
    assert_equal [ "coach", fee.id, "2027-01-05" ], [ notice.side, notice.data["fee_id"], notice.data["starts_on"] ]
    message = Push::Words.for(notice)
    assert_equal [ "HiCoach's fee changes on Tue 5 Jan 2027", "/wallet", false, "other" ], [ message.title, message.address, message.alarm, message.channel ]
    assert_equal "From Tue 5 Jan 2027, HiCoach takes 5% + S$2 from each payment, and 5% + S$1 + S$0.75 an hour from a package. " \
                 "Until then it takes 3.6% + S$1 from each payment, and 3.6% + S$0.50 + S$0.50 an hour from a package. " \
                 "Lessons, classes and packages booked before that day keep the fee they were booked at. " \
                 "From that day, the new fee is on new bookings, on the weeks a weekly lesson or class adds, and on a package that renews.",
                 message.body

    assert_equal notices("fee_change").count, emails.size
    mail = emails.find { _1.to == [ users(:daniel).email ] }
    assert_equal [ "HiCoach's fee changes on Tue 5 Jan 2027", "HiCoach <no-reply@hicoach.app>" ], [ mail.subject, mail[:from].value ]
    text = mail.text_part.body.to_s.squish
    assert_includes text, "Hi Daniel, From Tue 5 Jan 2027, HiCoach takes 5% + S$2 from each payment, and 5% + S$1 + S$0.75 an hour from a package."
    assert_includes text, "Lessons, classes and packages booked before that day keep the fee they were booked at."
    assert_includes mail.html_part.body.to_s, "Until then it takes 3.6% + S$1 from each payment"
    assert_not_includes text, "no longer want"
  end

  test "a coach who stopped reminder emails still gets the email; a switched-off coach gets neither" do
    users(:daniel).update!(reminder_emails_stopped_at: Time.current)
    mei = coach_profiles(:mei).user
    mei.update!(switched_off_at: Time.current)
    enter_and_tell
    assert notices("fee_change").exists?(user: users(:daniel))
    assert(emails.any? { _1.to == [ users(:daniel).email ] })
    assert_not notices("fee_change").exists?(user: mei)
    assert(emails.none? { _1.to == [ mei.email ] })
  end

  test "the telling run twice tells each coach once" do
    fee = enter_and_tell
    told = notices("fee_change").count
    assert_no_difference [ -> { Notification.count }, -> { emails.size } ] do
      perform_enqueued_jobs { Fees::Told.send_for(fee, "fee_change") }
    end
    # A coach who was missed (a fault part of the way) is told by the next run, and nobody else again.
    notices("fee_change").find_by!(user: users(:daniel)).destroy!
    perform_enqueued_jobs { FeeNoticeJob.perform_now(fee.id, "fee_change") }
    assert_equal told, notices("fee_change").count
  end

  test "a cancelled change tells every coach it is off, and what the fee stays" do
    fee = enter_and_tell
    emails.clear
    perform_enqueued_jobs { Fees::Change.cancel!(fee, staff: sam) }
    notice = notices("fee_change_cancelled").find_by!(user: users(:daniel))
    message = Push::Words.for(notice)
    assert_equal [ "HiCoach's fee isn't changing on Tue 5 Jan 2027",
                   "The change to HiCoach's fee from Tue 5 Jan 2027 is off. HiCoach still takes 3.6% + S$1 from each payment, " \
                   "and 3.6% + S$0.50 + S$0.50 an hour from a package.", "/wallet" ], [ message.title, message.body, message.address ]
    assert_equal notices("fee_change").count, notices("fee_change_cancelled").count
    assert_equal [ "HiCoach's fee isn't changing on Tue 5 Jan 2027" ], emails.map(&:subject).uniq
    assert_equal notices("fee_change_cancelled").count, emails.size
  end

  test "a change called off before anyone was told is told to nobody, and a coach who never heard of it isn't told it is off" do
    fee = enter
    Fees::Change.cancel!(fee, staff: sam)
    assert_no_difference -> { Notification.count } do
      perform_enqueued_jobs
    end

    heard = enter_and_tell(percent: "6")
    notices("fee_change").find_by!(user: users(:daniel)).destroy!
    perform_enqueued_jobs { Fees::Change.cancel!(heard, staff: sam) }
    assert_not notices("fee_change_cancelled").exists?(user: users(:daniel))
    assert_equal notices("fee_change").count, notices("fee_change_cancelled").count
    assert_operator notices("fee_change_cancelled").count, :>, 0
  end

  test "called off while the emails wait for the mail server: only that it is off is emailed" do
    fee = enter
    perform_enqueued_jobs(only: FeeNoticeJob)
    Fees::Change.cancel!(fee, staff: sam)
    3.times { perform_enqueued_jobs }
    assert_equal [ Fees::Told.title("fee_change_cancelled", notices("fee_change_cancelled").first.data) ], emails.map(&:subject).uniq
  end

  test "a change called off while coaches are being told stops there, and only the coaches told hear that it is off" do
    fee = enter
    record = Notify.method(:record)
    # The cancel is saved just after the first coach is told.
    cancelled_after_one = lambda do |**given|
      record.call(**given).tap { Fees::Change.cancel!(fee, staff: sam) unless Fee.find(fee.id).cancelled? }
    end
    Notify.stub(:record, cancelled_after_one) { Fees::Told.send_for(fee, "fee_change") }
    assert_equal 1, notices("fee_change").count
    assert_operator Fees::Told.coaches.count, :>, 1

    # The tellings that were queued (the change's own, which now tells nobody, and the cancel's), then their emails.
    2.times { perform_enqueued_jobs }
    assert_equal 1, notices("fee_change").count
    assert_equal notices("fee_change").pluck(:user_id), notices("fee_change_cancelled").pluck(:user_id)
    assert_equal [ "HiCoach's fee isn't changing on Tue 5 Jan 2027" ], emails.map(&:subject)
  end

  test "an email that couldn't be queued isn't marked as sent, and the next run sends it" do
    fee = enter
    queue_down = ->(*) { raise IOError, "the queue is down" }
    FeeMailer.stub(:change, queue_down) { assert_raises(IOError) { Fees::Told.send_for(fee, "fee_change") } }
    # Every coach has the notice in the app; none is marked as emailed.
    assert_equal Fees::Told.coaches.count, notices("fee_change").count
    assert_equal [ nil ], notices("fee_change").pluck(:emailed_at).uniq

    perform_enqueued_jobs { Fees::Told.send_for(fee, "fee_change") }
    assert_equal Fees::Told.coaches.count, notices("fee_change").count
    assert_equal notices("fee_change").pluck(:user_id).sort, emails.map { User.find_by!(email: _1.to.sole).id }.sort
    assert_empty notices("fee_change").where(emailed_at: nil)
  end

  test "an older notice keeps its words when the fee changes again" do
    enter_and_tell
    notice = notices("fee_change").find_by!(user: users(:daniel))
    travel_to t("2027-01-10 09:00")
    enter_and_tell(percent: "6", starts_on: "2027-02-01")
    assert_includes Push::Words.new(notice.reload).message.body, "Until then it takes 3.6% + S$1 from each payment"
    later = notices("fee_change").where(user: users(:daniel)).where.not(id: notice.id).sole
    assert_includes Push::Words.new(later).message.body,
                    "From Mon 1 Feb 2027, HiCoach takes 6% + S$2 from each payment, and 6% + S$1 + S$0.75 an hour from a package. " \
                    "Until then it takes 5% + S$2 from each payment"
  end
end
