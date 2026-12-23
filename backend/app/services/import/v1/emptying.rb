module Import
  module V1
    # May the live v2 be emptied before the import (bin/rails v1:empty; docs/deploy/cutover.md, step 5)? Emptying
    # deletes everything, so it is refused, with nothing changed, unless what is there is only what that step expects:
    #
    # - people: the stores' reviewers, staff, and people an earlier try of the import brought. Anyone else joined v2
    #   themselves.
    # - money: no payment, card, bank account or payout, or exactly the number of rows the person running it was shown
    #   and gave back (money_rows: the test card of a night that ended in a no-go). The refusal names the payments that
    #   are still at Airwallex, held or taken, because emptying doesn't let them go.
    # - the jobs are off. Once v2 is live they are always on, so this is also what stops it from running on another day.
    class Emptying
      class Refused < StandardError; end

      # Rows that stand for real money or a way to pay or be paid.
      MONEY = %w[card_payments package_purchases class_months coach_earnings withdrawals unpaid_charges coach_bank_accounts payment_cards].freeze

      def initialize(money_rows: 0, now: Time.current)
        @money_rows = money_rows
        @now = now
      end

      # Counts only, never a name or an address.
      def check!
        refuse "The jobs are on, or stopped less than 5 minutes ago. Switch them off, wait 5 minutes and try again." if jobs_on?
        refuse "People who joined v2 themselves: #{others}. They are not reviewers, staff or moved from v1. Tell Claude." if others.positive?
        return if money.values.sum == @money_rows

        where = " (#{money.map { |table, count| "#{table}: #{count}" }.join(', ')})" if money.any?
        refuse "Rows of real money or cards: #{money.values.sum}#{where}. Expected: #{@money_rows}.#{at_airwallex} Tell Claude."
      end

      private

      def jobs_on? = SolidQueue::Process.exists?(last_heartbeat_at: (@now - JobsHealth::QUIET)..)

      def others
        @others ||= User.where.not("email LIKE ?", "%#{Emails::REVIEWERS}")
                        .where.not(id: StaffMember.active.where.not(user_id: nil).select(:user_id))
                        .where.not(id: V1Import.where(v2_table: "users").select(:v2_id)).count
      end

      def money
        @money ||= MONEY.index_with { |table| ApplicationRecord.connection.select_value("SELECT count(*) FROM #{table}") }.reject { |_, count| count.zero? }
      end

      # Emptying makes HiCoach forget these, and gives nobody their money back: a person lets each go at Airwallex first.
      def at_airwallex
        ids = [ CardPayment.where.not(status: %w[failed released]), PackagePurchase.where.not(status: "failed"), ClassMonth.where.not(status: "failed") ]
              .flat_map { _1.where.not(intent_id: nil).pluck(:intent_id) }
        " Held or taken at Airwallex, to cancel or pay back there first: #{ids.join(', ')}." if ids.any?
      end

      def refuse(why) = raise(Refused, "#{why} Nothing was deleted.")
    end
  end
end
