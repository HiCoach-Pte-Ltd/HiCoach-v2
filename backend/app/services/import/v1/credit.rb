module Import
  module V1
    # Packages on sale, and credit balances with their expiry (docs/superpowers/plans/2026-12-12-v1-import.md,
    # piece 5; docs/migration/v1-findings.md, section 3, "Import rule for credits", steps 1 to 3). Runs after
    # Coaches and Students.
    #
    # Credit: one batch for each student and coach, Tennis, from v1's wallets. Minutes are the hours left times
    # 60, rounded to a whole minute; two wallets for one pair are added together and keep the later expiry. A
    # batch has no purchase attached, which is what stops v2 paying the coach a second time (v1 paid the coach
    # when the package was bought), and its source is "moved". Balances are carried as v1 shows them, free
    # credit included (findings 9.16, recommended until Joshua answers it). Piece 7 adds the minutes v1 had
    # already taken for open credit lessons.
    #
    # Wallets left out, with the reason code the report counts:
    #   coach_not_moved, student_not_moved   piece 3 or 4 left one side out
    #   no_credit_left                       nothing left to book with
    #   expired_in_v1                        the expiry has passed (v1 deletes these within the hour)
    #   no_expiry_date                       v2 needs one; a person decides (docs/roadmap.md, "Questions for Joshua")
    #
    # Packages: v1 prices a package as the coach's rate times its hours less the discount, a percent. v2 keeps
    # that as a discount and rounds the price up to the whole dollar, as it does for every discounted package.
    # Packages left out: deleted_in_v1, coach_not_moved, coach_has_no_rate, hours_outside_2_to_100,
    # discount_not_a_whole_percent (v2 takes whole percents only), price_under_its_fee.
    class Credit
      WALLETS = <<~SQL.freeze
        SELECT id, coach_id, student_id, round(coalesce(available_credits, 0) * 60)::integer AS minutes,
               coalesce(available_credits, 0) * 60 <> round(coalesce(available_credits, 0) * 60) AS rounded,
               (expired_at AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Singapore')::date::text AS expires_on, updated_at
        FROM wallets ORDER BY id
      SQL
      PACKAGES = <<~SQL.freeze
        SELECT id, coach_id, credits, coalesce(discount_rate, 0) AS discount, coalesce(discount_rate, 0) <> round(coalesce(discount_rate, 0)) AS fractional,
               status, deleted_at, created_at, updated_at
        FROM lesson_packages ORDER BY created_at, id
      SQL

      def call(report)
        @now = Time.current
        @records = []
        @tennis = Sport.where("lower(name) = 'tennis'").pick(:id)
        @profiles = V1Import.where(v1_table: "coaches", v2_table: "coach_profiles").pluck(:v1_id, :v2_id).to_h
        batches(report)
        packages(report)
        @records.each_slice(1000) { V1Import.insert_all!(_1) }
      end

      private

      def batches(report)
        wallets = Source.rows(WALLETS)
        learners = V1Import.where(v1_table: "students", v2_table: "learners").pluck(:v1_id, :v2_id).to_h
        payers = Learner.where(id: learners.values.uniq).pluck(:id, :user_id).to_h
        skipped = wallets.to_h do |row|
          [ row["id"], if !@profiles.key?(row["coach_id"]) then "coach_not_moved"
                       elsif !learners.key?(row["student_id"]) then "student_not_moved"
                       elsif row["minutes"].to_i <= 0 then "no_credit_left"
                       elsif row["expires_on"].nil? then "no_expiry_date"
                       elsif Date.iso8601(row["expires_on"]) < Time.current.to_date then "expired_in_v1"
                       end ]
        end.compact
        kept = wallets.reject { skipped.key?(_1["id"]) }

        # Two v1 students of one login are one payer, so the pair is the coach and the payer.
        groups = kept.group_by { [ @profiles[_1["coach_id"]], payers[learners[_1["student_id"]]] ] }
        rows = groups.map do |(coach, payer), list|
          { id: SecureRandom.uuid, payer_id: payer, coach_profile_id: coach, sport_id: @tennis, source: "moved",
            minutes: list.sum { _1["minutes"].to_i }, expires_on: list.map { Date.iso8601(_1["expires_on"]) }.max,
            added_at: list.map { _1["updated_at"] }.max, created_at: @now, updated_at: @now }
        end
        CreditBatch.insert_all!(rows) if rows.any?

        written = groups.values.zip(rows).flat_map { |list, batch| list.map { [ _1["id"], batch[:id] ] } }.to_h
        record("wallets", written, skipped, v2_table: "credit_batches")
        report.add("wallets", in_v1: wallets.size, written: rows.size, skipped: skipped.values.tally,
                              joined: { "added_to_the_same_pair" => kept.size - rows.size }.reject { |_, n| n.zero? },
                              notes: { "minutes_rounded" => kept.count { truthy?(_1["rounded"]) } }.reject { |_, n| n.zero? })
      end

      def packages(report)
        packages = Source.rows(PACKAGES)
        rates = CoachSport.where(coach_profile_id: @profiles.values, sport_id: @tennis).pluck(:coach_profile_id, :hourly_rate_cents).to_h
        priced = {}
        skipped = packages.to_h do |row|
          coach = @profiles[row["coach_id"]]
          hours = row["credits"].to_i
          percent = BigDecimal(row["discount"].to_s).to_i
          cents = Package.discounted_price_cents(rates[coach], hours, percent) if rates[coach] && Package::HOURS.cover?(hours) && !truthy?(row["fractional"])
          reason = if row["deleted_at"] then "deleted_in_v1"
          elsif coach.nil? then "coach_not_moved"
          elsif rates[coach].nil? then "coach_has_no_rate"
          elsif !Package::HOURS.cover?(hours) then "hours_outside_2_to_100"
          elsif truthy?(row["fractional"]) || percent.negative? || percent > Package::DISCOUNTS.max then "discount_not_a_whole_percent"
          elsif cents < Package.min_price_cents(hours) then "price_under_its_fee"
          end
          priced[row["id"]] = [ coach, hours, percent, cents ] unless reason
          [ row["id"], reason ]
        end.compact

        rows = priced.map do |v1_id, (coach, hours, percent, cents)|
          row = packages.find { _1["id"] == v1_id }
          { id: SecureRandom.uuid, coach_profile_id: coach, sport_id: @tennis, hours:, price_cents: cents,
            discount_percent: (percent if percent.positive?), payout: "upfront",
            status: row["status"].to_s == "active" ? "active" : "paused", created_at: row["created_at"], updated_at: row["updated_at"] }
        end
        Package.insert_all!(rows) if rows.any?

        record("lesson_packages", priced.keys.zip(rows.map { _1[:id] }).to_h, skipped, v2_table: "packages")
        report.add("lesson_packages", in_v1: packages.size, written: rows.size, skipped: skipped.values.tally,
                                      notes: { "paused" => rows.count { _1[:status] == "paused" } }.reject { |_, n| n.zero? })
      end

      def truthy?(value) = [ true, "t", "true" ].include?(value)

      def record(v1_table, written, skipped, v2_table:)
        @records.concat(written.map { |v1_id, v2_id| { v1_table:, v1_id:, v2_table:, v2_id:, skip_reason: nil, created_at: @now } })
        @records.concat(skipped.map { |v1_id, reason| { v1_table:, v1_id:, v2_table: nil, v2_id: nil, skip_reason: reason, created_at: @now } })
      end
    end
  end
end
