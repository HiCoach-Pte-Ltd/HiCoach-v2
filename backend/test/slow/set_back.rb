require "test_helper"
require "support/bad_week"

# The database goes back 1 or 20 hours, at 38 moments of the week in BadWeek, and Airwallex keeps what it did since
# (docs/deploy/bad-days.md, "The data is gone or wrong"). The page's order is then followed: the jobs are off, what
# Payments::LostHours names is undone, the payouts it names are held back, people do again what was lost, and the jobs
# start. In the end each card has paid once, nothing is left held and no coach was paid twice.
#
# About 4 minutes, so it isn't in the suite: bin/rails test test/slow/set_back.rb
class SetBack < ActiveSupport::TestCase
  include BadWeek

  MOMENTS = (5..12).flat_map { |day| [ 3, 9, 13, 17, 21 ].map { |hour| format("2027-01-%02d %02d:06", day, hour) } }.select { _1 > "2027-01-05 13" }

  PAYOUTS_APPROVED = "2027-01-10 10:30"

  MOMENTS.product([ 1, 20 ]).each do |at, hours|
    test "back #{hours} h at #{at}" do
      set_back(at, hours)
      assert_empty wrong_after
    end
  end

  # What the page warns of: one S$80 charge that nobody undid is taken twice, and the list still names it.
  test "one that was forgotten" do
    set_back("2027-01-06 21:06", 20) { |undo| undo.drop(1) }
    assert_not_empty Payments::LostHours.new(since: t("2027-01-06 01:06"), now: Time.current).call.grep(/\A(GIVE BACK|CANCEL IT)/)
    assert_not_empty wrong_after
  end

  private

  def set_back(at, hours)
    database = ActiveRecord::Base.connection
    back_to = t(at) - hours.hours
    saved = nil
    run_week do |clock|
      if saved.nil? && clock > back_to
        database.execute("SAVEPOINT back_to")
        # The jobs that waited are in the same database, so they go back too.
        saved = @queue.instance_variable_get(:@later).dup
      end
      next if @gone_back || clock < t(at)

      @gone_back = true
      @bank.settle_transfers
      database.execute("ROLLBACK TO SAVEPOINT back_to")
      database.clear_query_cache
      @queue.instance_variable_set(:@later, saved)
      forget_what_is_gone
      undo = Payments::LostHours.new(since: back_to, now: clock + 11.minutes).call
      undo = yield(undo) if block_given?
      undo.each { |line| put_right(line) }
      do_again(back_to, clock)
    end
  end

  def forget_what_is_gone
    [ @ann, @ben, @cat, @dan, @eve, @fay, @gil, @hal, @kim, @mia, @ned ].each(&:reload)
    @class = nil unless @class && GroupClass.exists?(@class.id)
    @link = nil unless @link && PackageLink.exists?(@link.id)
  end

  def put_right(line)
    id = line[/(?:Payment|Transfer) (\w+)/, 1]
    if line.start_with?("CANCEL IT") then @bank.release(id)
    elsif line.start_with?("GIVE BACK") then @bank.refund_in_web_app(id, (line[/S\$([\d.]+)/, 1].to_f * 100).round)
    elsif line.start_with?("HOLD BACK") then (@sent_before ||= []) << id
    end
  end

  # People press what they pressed in the lost hours, late and in order. What needs a job first (a lesson that is over
  # must be charged before anyone disagrees about it) they press again once the jobs have run. Staff approve no payout
  # that was named.
  def do_again(from, to)
    acts = week.select { |at, _| at > from && at <= to && !(@sent_before && at == t(PAYOUTS_APPROVED)) }.sort.flat_map(&:last)
    acts = acts.select { |act| again_later?(act) }
    run_jobs
    acts.each { |act| again_later?(act) }
  end

  def again_later?(act)
    act.call
    false
  rescue Requests::Refused, Admin::Refused, ActiveRecord::RecordNotFound
    true
  rescue NoMethodError => e
    raise unless e.receiver.nil? && e.name == :outcome # BadWeek's decide, before anyone disagreed

    true
  end

  def wrong_after
    given_back = @bank.refunds.values.select { _1[:request_id].nil? }.sum { _1[:amount_cents] }
    taken = @bank.captured.sum(&:last) - given_back
    recorded = CardPayment.where(status: "charged").sum(:charged_cents) + PackagePurchase.paid.sum(:charged_cents)
    wrong = wrong_lessons(Time.current) + wrong_credit
    wrong << "Airwallex took #{taken} after what was given back, HiCoach recorded #{recorded}" if taken != recorded
    known = CardPayment.where(status: "held").pluck(:intent_id)
    wrong += @bank.held.reject { |id, _| known.include?(id) }.map { |id, cents| "#{cents} is still held (#{id})" }
    sent = @bank.payouts.reject { |_, made| made[:state] == "FAILED" }.values.sum { _1[:amount_cents] }
    wrong << "#{sent} sent to a coach who earned less" if sent > earnings.where("amount_cents > 0").sum(:amount_cents)
    wrong << "sent twice: #{@bank.payouts.values.map { _1[:amount_cents] }}" if @bank.payouts.values.map { _1[:amount_cents] }.tally.any? { _2 > 1 }
    wrong
  end
end
