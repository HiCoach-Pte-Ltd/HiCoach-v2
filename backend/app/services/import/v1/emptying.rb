module Import
  module V1
    # May the live v2 be emptied before the import (bin/rails v1:empty; docs/deploy/cutover.md, step 5)? Emptying
    # deletes everything, so it is refused, with nothing changed, unless what is there is only what that step expects,
    # or whoever runs it has looked at the rest and says so (docs/deploy/cutover.md, "If it is a no-go"):
    #
    # - people: the stores' reviewers, staff, and people an earlier try of the import brought. Anyone else joined v2
    #   themselves; exactly that many are let go when their number is given back (people:).
    # - rows of money: no payment, card, bank account or payout, or exactly the number given back (money_rows:).
    # - money at Airwallex, held, taken or sent to a coach: never let through by a number. Emptying makes HiCoach forget it
    #   and gives nobody their money back, so each is named until it is settled at Airwallex and given back by its own
    #   id (settled:). One that comes in while the backup is made isn't among those, and stops it.
    # - the jobs are off. Once v2 is live they are always on, so this is also what stops it from running on another day.
    #
    # The pictures of coaches' IDs are deleted from their bucket first; if that can't be done, nothing is emptied.
    #
    # The refusal is kept in the server's log: it has ids, amounts and pages of the admin panel, never a name or an address.
    class Emptying
      class Refused < StandardError; end

      # Rows that stand for real money or a way to pay or be paid.
      MONEY = %w[card_payments package_purchases class_months coach_earnings withdrawals unpaid_charges coach_bank_accounts payment_cards].freeze
      PANEL = "admin.hicoach.app".freeze

      def initialize(money_rows: 0, people: 0, settled: [], now: Time.current)
        @money_rows = money_rows
        @people = people
        @settled = settled
        @now = now
      end

      def check!
        refuse [ "The jobs are on, or stopped less than 5 minutes ago. Switch them off, wait 5 minutes and try again." ] if jobs_on?

        found = [ *joined, *at_airwallex, *rows ]
        refuse [ *found, "Tell Claude." ] if found.any?
      end

      # Deletes every row of every database of v2's: people, money, cache, waiting jobs. Each database is emptied by one
      # statement, so a run that stops leaves it full or empty, and the same command can be run again.
      def self.empty!
        delete_id_pictures!
        ActiveRecord::Tasks::DatabaseTasks.with_temporary_pool_for_each(env: Rails.env) { |pool| pool.with_connection { truncate(_1) } }
      end

      def self.delete_id_pictures!
        ::Coach::IdPictures.delete_files!
      rescue MediaStore::Unavailable => e
        raise Refused, "The pictures of coaches' IDs couldn't be deleted (#{e.message}). Try again, or tell Claude.\nNo row was deleted."
      end

      def self.truncate(connection)
        tables = connection.tables - [ connection.pool.schema_migration.table_name, connection.pool.internal_metadata.table_name ]
        connection.execute("TRUNCATE #{tables.map { connection.quote_table_name(_1) }.join(', ')}") if tables.any?
      end

      private

      def jobs_on? = SolidQueue::Process.exists?(last_heartbeat_at: (@now - JobsHealth::QUIET)..)

      def joined
        others = User.where.not("email LIKE ?", "%#{Emails::REVIEWERS}")
                     .where.not(id: StaffMember.active.where.not(user_id: nil).select(:user_id))
                     .where.not(id: V1Import.where(v2_table: "users").select(:v2_id)).includes(:coach_profile).order(:created_at).to_a
        return [] if others.size == @people

        [ "People who joined v2 themselves: #{others.size}. Expected: #{@people}. They are not reviewers, staff or moved from v1.",
          *others.map { "- #{page(_1)}" } ]
      end

      def at_airwallex
        left = (Paid.left + payouts).reject { |id, _| @settled.include?(id) }
        return [] if left.empty?

        [ "Money at Airwallex that HiCoach would forget: #{left.size}. Open each at Airwallex, and return only what it shows as " \
          "still taken and not disputed.", *left.map { |id, line| "- #{id}: #{line}" } ]
      end

      # Money on its way to a coach, or with them: it can't be called back.
      def payouts
        Payout.where.not(status: "failed").includes(withdrawal: { coach_profile: :user }).order(:created_at).map do |payout|
          [ payout.airwallex_id || payout.request_id,
            "payout of #{Copy.money(payout.amount_cents)} to a coach, #{payout.status == 'starting' ? 'maybe sent' : 'sent'}. " \
            "#{page(payout.withdrawal.coach_profile.user)}" ]
        end
      end

      def rows
        money = MONEY.index_with { |table| ApplicationRecord.connection.select_value("SELECT count(*) FROM #{table}") }.reject { |_, count| count.zero? }
        return [] if money.values.sum == @money_rows

        where = " (#{money.map { |table, count| "#{table}: #{count}" }.join(', ')})" if money.any?
        [ "Rows of real money or cards: #{money.values.sum}#{where}. Expected: #{@money_rows}." ]
      end

      # Whoever is or was on the staff list has no page among the students.
      def self.page(user)
        return "Staff, no page: #{user.id}" if user.coach_profile.nil? && StaffMember.exists?(user_id: user.id)

        user.coach_profile ? "#{PANEL}/coaches/#{user.coach_profile.id}" : "#{PANEL}/students/#{user.id}"
      end
      def page(user) = self.class.page(user)

      def refuse(why) = raise(Refused, [ *why, "Nothing was deleted." ].join("\n"))

      # What students paid that is still at Airwallex, each as its id there and where it stands.
      class Paid
        def self.left
          # Credit from money taken early is a purchase too, of the same payment: named once, as the payment.
          [ CardPayment, PackagePurchase.packages, ClassMonth ].flat_map do |kind|
            kind.where.not(intent_id: nil).includes(:payer).order(:created_at).filter_map { new(_1).entry }
          end
        end

        def initialize(record)
          @record = record
          @records = [ record, *PackagePurchase.where(card_payment_id: record.id) ]
        end

        def entry
          stands = standing
          [ @record.intent_id, "#{stands}. #{Emptying.page(@record.payer)}" ] if stands
        end

        private

        # nil when nothing of it is left.
        def standing
          unless taken?
            return "#{money(asked)} held, not taken: cancel it" if @record.status == "held" && @record.charged_cents.nil?
            return "#{money(taken)} asked for, not heard to be taken: cancel it there if it wasn't" if %w[starting needs_action held].include?(@record.status)

            return
          end

          back = refunds.select { _1.status == "done" }.sum(&:amount_cents)
          lost = disputes.select(&:money_taken?).sum(&:amount_cents)
          return if back + lost >= taken

          [ "#{money(taken)} taken", ("#{money(back)} of it paid back" if back.positive?),
            *refunds.reject { _1.status == "done" }.map { "#{money(_1.amount_cents)} of it to go back: #{_1.standing}" },
            *disputes.reject { Array(CardDispute::RETURNED_STATUSES).include?(_1.status) }.map { "disputed for #{money(_1.amount_cents)}: #{_1.status}" } ].compact.join(", ")
        end

        # Whatever it was doing, money staff were asked to settle was taken. A try at a package that had failed when
        # Airwallex took the money after all is known by the refund it waits for.
        def taken?
          %w[charged credited paid].include?(@record.status) || refunds.any? || @record.try(:taken_early_at).present? ||
            @record.try(:left_over_payment).present?
        end

        def asked = @record.is_a?(PackagePurchase) ? @record.price_cents - @record.promo_off_cents : @record.amount_cents

        def taken
          @record.try(:charged_cents).to_i.nonzero? || asked
        end

        def refunds = @refunds ||= of(CardRefund)
        def disputes = @disputes ||= of(CardDispute)
        def of(kind) = @records.flat_map { kind.where(_1.model_name.singular => _1).order(:created_at).to_a }
        def money(cents) = Copy.money(cents)
      end
      private_constant :Paid
    end
  end
end
