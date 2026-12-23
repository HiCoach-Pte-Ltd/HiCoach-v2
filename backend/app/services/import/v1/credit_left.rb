module Import
  module V1
    # Credit v1 still shows somebody and the import left behind (bin/rails v1:credit_left), so that staff can write to
    # each person before the night (docs/deploy/cutover.md, "Before the night"). Run on a rehearsal, after its import.
    # It writes nothing. On Google Cloud whatever a job prints is kept in the server's log, so it gives ids only,
    # never a name or an address: staff open the person by the v2 id in the admin panel.
    module CreditLeft
      WALLETS = "SELECT id, student_id, coach_id, round(coalesce(available_credits, 0) * 60)::integer AS minutes FROM wallets ORDER BY id".freeze

      # The wallets left out with something in them, each with its "reason".
      def self.wallets
        reasons = V1Import.where(v1_table: "wallets").where.not(skip_reason: [ nil, "no_credit_left" ]).pluck(:v1_id, :skip_reason).to_h
        Source.rows(WALLETS).filter_map { _1.merge("reason" => reasons[_1["id"]]) if reasons.key?(_1["id"]) && _1["minutes"].to_i.positive? }
      end

      # What v1:credit_left prints. The most credit comes first.
      def self.list
        raise Checks::NothingImported, "v2 holds no import from v1, so there is nothing to list." unless V1Import.exists?

        left = Run.without_sql_log { wallets }
        learners = V1Import.where(v1_table: "students", v1_id: left.pluck("student_id"), v2_table: "learners").pluck(:v1_id, :v2_id).to_h
        logins = Learner.where(id: learners.values).pluck(:id, :user_id).to_h
        [ "v1 credit that didn't move: #{left.size} #{'balance'.pluralize(left.size)}. Nothing was written.",
          *left.sort_by { -_1["minutes"].to_i }.map do |wallet|
            login = logins[learners[wallet["student_id"]]]
            "#{Copy.duration(wallet["minutes"].to_i)}, #{wallet["reason"]}: #{login ? "v2 login #{login}" : 'not in v2'}, " \
              "v1 student #{wallet["student_id"]}, v1 coach #{wallet["coach_id"]}"
          end ].join("\n")
      end
    end
  end
end
