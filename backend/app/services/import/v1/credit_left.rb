module Import
  module V1
    # Credit v1 still shows somebody and the import left behind (bin/rails v1:credit_left), so that staff can write to
    # each person before the night (docs/deploy/cutover.md, "Before the night"). Run on a rehearsal, after its import.
    # It writes nothing. On Google Cloud whatever a job prints is kept in the server's log, so it gives ids only,
    # never a name or an address: staff open the person by the v2 id in the admin panel.
    #
    # It lists too what v1 had taken already, credit or card money, for a lesson that isn't over in v1 and didn't move:
    # neither the lesson nor what was paid for it is in v2. Card money
    # v1 gave back or owes back is left out: v1 settles those.
    module CreditLeft
      WALLETS = "SELECT id, student_id, coach_id, round(coalesce(available_credits, 0) * 60)::integer AS minutes FROM wallets ORDER BY id".freeze

      TAKEN = <<~SQL.freeze
        SELECT b.id, b.student_id, b.coach_id, b.payment_type IS DISTINCT FROM 'card' AS by_credit,
               greatest(coalesce((SELECT sum(duration_minutes) FROM booking_items WHERE booking_id = b.id), 0), 0)::integer AS minutes,
               (SELECT coalesce(sum(p.amount), 0) FROM payment_transactions p WHERE p.payable_type = 'Booking' AND p.payable_id = b.id
                AND p.transaction_type = 'captured' AND p.status = 'succeeded')::bigint AS cents
        FROM bookings b
        WHERE b.lesson_package_id IS NULL AND b.deleted_at IS NULL
          AND NOT (b.payment_type IS NOT DISTINCT FROM 'card' AND (coalesce(b.is_refund, false) OR coalesce(b.wait_refund, false)))
          AND b.status IN ('waiting_for_confirmation', 'upcoming', 'cancellation_pending') ORDER BY b.id
      SQL

      # The wallets left out with something in them, each with its "reason".
      def self.wallets
        reasons = V1Import.where(v1_table: "wallets").where.not(skip_reason: [ nil, "no_credit_left" ]).pluck(:v1_id, :skip_reason).to_h
        Source.rows(WALLETS).filter_map { _1.merge("reason" => reasons[_1["id"]]) if reasons.key?(_1["id"]) && _1["minutes"].to_i.positive? }
      end

      # The lessons left out that v1 had taken credit or card money for, each with its "reason".
      def self.taken
        reasons = V1Import.where(v1_table: "bookings").where.not(skip_reason: nil).pluck(:v1_id, :skip_reason).to_h
        Source.rows(TAKEN).filter_map { _1.merge("reason" => reasons[_1["id"]]) if reasons.key?(_1["id"]) && _1[by_credit?(_1) ? "minutes" : "cents"].to_i.positive? }
      end

      def self.by_credit?(row) = [ true, "t" ].include?(row["by_credit"])

      # What v1:credit_left prints. The most credit comes first.
      def self.list
        raise Checks::NothingImported, "v2 holds no import from v1, so there is nothing to list." unless V1Import.exists?

        left, taken = Run.without_sql_log { [ wallets, self.taken ] }
        learners = V1Import.where(v1_table: "students", v1_id: (left + taken).pluck("student_id"), v2_table: "learners").pluck(:v1_id, :v2_id).to_h
        logins = Learner.where(id: learners.values).pluck(:id, :user_id).to_h
        [ "v1 credit that didn't move: #{left.size} #{'balance'.pluralize(left.size)}. Nothing was written.",
          *left.sort_by { -_1["minutes"].to_i }.map do |wallet|
            "#{Copy.duration(wallet["minutes"].to_i)}, #{wallet["reason"]}: #{who(wallet, logins[learners[wallet["student_id"]]])}"
          end,
          "Taken in v1 for lessons it hasn't finished, which didn't move: #{taken.size}.",
          *taken.map do |row|
            what = by_credit?(row) ? "#{Copy.duration(row["minutes"].to_i)} of credit" : "#{Copy.money(row["cents"].to_i)} by card"
            "#{what}, #{row["reason"]}: #{who(row, logins[learners[row["student_id"]]])}, v1 booking #{row["id"]}"
          end ].join("\n")
      end

      def self.who(row, login) = "#{login ? "v2 login #{login}" : 'not in v2'}, v1 student #{row["student_id"]}, v1 coach #{row["coach_id"]}"
      private_class_method :who
    end
  end
end
