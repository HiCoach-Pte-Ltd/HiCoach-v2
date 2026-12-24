module Import
  module V1
    # Coaches: v1's coaches, their schedules, weekly and daily hours and blocked dates become v2's coach
    # profiles, Tennis with its rate, weekly hours and holidays (docs/superpowers/plans/2026-12-12-v1-import.md,
    # piece 3; docs/migration/v1-findings.md, section 3, "Accounts" and "Availability"). Runs after People,
    # whose rows in v1_imports say which v2 login each v1 user became. Photos and videos come with piece 10.
    #
    # Coaches left out, with the reason code the report counts:
    #   deleted_in_v1           the coach row is deleted
    #   login_not_moved         piece 1 left the coach's login out
    #   two_coach_rows_in_v1    the login has more than one live coach row; which is the real one can't be told
    #   profile_already_in_v2   the login already has a coach profile made in v2, which is kept as it is
    #
    # Hours. v1's phone app turns the coach's local hours into a UTC moment before sending them
    # (`.toUtc()` in v1's set_schedule_state.dart), and names the weekday as the coach saw it. So the time of
    # day is that moment in Singapore time, and the weekday is the one v1 names. v1 keeps hours as 1-hour
    # pieces; touching pieces on one day are joined into one block. "Same time every day" (daily hours) is
    # the same blocks on all seven days. Every v1 row of hours is recorded against the coach's profile, as
    # one v1 row can become seven v2 rows.
    #
    # A coach v1 hid from its search comes in with "Show me in Find a coach" off, and stays out until they
    # turn it on. Where v1 has no such yes-or-no column every coach comes in with it on, as v2 starts them, and
    # the report counts them (hidden_from_search_v1_columns_not_as_expected); it doesn't stop the import.
    #
    # A date with other hours than usual keeps them (SingleDateHours), each piece in Singapore time as above. One is left
    # behind, for a person to settle, when its hours can't be told for sure: no date, no hours and no "blocked", or a
    # piece past midnight. The check lists those (ChangedHours).
    #
    # Blocked dates become one-day holidays, neighbouring days joined. v1 reads a blocked date in the zone
    # written beside it and shows it on the day that midnight falls in the viewer's zone
    # (Schedule#blocked_calendar_dates_in_time_zone); the same is done here for Singapore.
    class Coaches
      COACHES = <<~SQL.freeze
        SELECT id, user_id, bio, verified, %<hidden>s AS hidden, deleted_at, created_at, updated_at,
               round(hourly_rate * 100)::integer AS rate_cents, hourly_rate IS NOT NULL AND hourly_rate <> round(hourly_rate) AS rate_has_cents
        FROM coaches ORDER BY created_at, id
      SQL
      SCHEDULES = "SELECT id, coach_id, buffer_time_minutes, same_time_everyday FROM schedules ORDER BY created_at, id".freeze
      # The time of day in Singapore, in minutes; a piece that ends at midnight ends at 0 here.
      MINUTES = "(extract(hour FROM %<c>s AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Singapore') * 60 + " \
                "extract(minute FROM %<c>s AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Singapore'))::integer".freeze
      WEEKLY = "SELECT id, schedule_id, weekday, #{format(MINUTES, c: 'start_time')} AS starts, " \
               "#{format(MINUTES, c: 'end_time')} AS ends FROM weekly_availabilities ORDER BY id".freeze
      DAILY = "SELECT id, schedule_id, #{format(MINUTES, c: 'start_time')} AS starts, " \
              "#{format(MINUTES, c: 'end_time')} AS ends FROM daily_availabilities ORDER BY id".freeze
      DATES = "SELECT id, schedule_id, date::text AS date, unavailable, time_zone, created_at " \
              "FROM specific_date_availabilities ORDER BY id".freeze
      SLOTS = "SELECT id, specific_date_availability_id AS date_id, #{format(MINUTES, c: 'start_time')} AS starts, " \
              "#{format(MINUTES, c: 'end_time')} AS ends FROM specific_date_availability_slots ORDER BY id".freeze
      WEEKDAYS = %w[monday tuesday wednesday thursday friday saturday sunday].freeze
      DAY = WeeklyAvailability::MINUTES_IN_DAY
      # The reason of a date whose other hours can't be told for sure.
      SPECIAL_HOURS = "special_hours_to_settle_by_hand".freeze

      # Pieces that overlap or touch become one block.
      def self.join(spans)
        spans.sort.each_with_object([]) do |(starts, ends), joined|
          if joined.any? && starts <= joined.last[1]
            joined.last[1] = [ joined.last[1], ends ].max
          else
            joined << [ starts, ends ]
          end
        end
      end

      # The Singapore date of a row of DATES, or nil when it has none.
      def self.singapore_date(row)
        date = Date.iso8601(row["date"]) if row["date"].present?
        date && zone(row["time_zone"]).local(date.year, date.month, date.day).in_time_zone.to_date
      end

      # As v1 reads the zone text: a zone name, a "+08:00" offset, or else UTC.
      def self.zone(name)
        ActiveSupport::TimeZone[name.to_s] ||
          (ActiveSupport::TimeZone.all.find { _1.formatted_offset == name } if name.to_s.match?(/\A[+-]\d{2}:\d{2}\z/)) ||
          ActiveSupport::TimeZone["UTC"]
      end
      private_class_method :zone

      # hidden: what a test puts in place of the real name of v1's column.
      def initialize(hidden: "hidden_from_search")
        @hidden = hidden
      end

      def call(report)
        @now = Time.current
        @report = report
        @records = []
        @hidden_known = Source.columns("coaches")[@hidden] == "boolean"
        coaches = Source.rows(format(COACHES, hidden: @hidden_known ? @hidden : "false"))
        profiles = coach_profiles(coaches)
        schedules = schedules(profiles)
        hours(schedules)
        blocked_dates(schedules)
        @records.each_slice(1000) { V1Import.insert_all!(_1) }
      end

      private

      # v1 coach id => v2 coach profile id, for the coaches written.
      def coach_profiles(coaches)
        logins = V1Import.where(v1_table: "users", v2_table: "users").pluck(:v1_id, :v2_id).to_h
        live = coaches.reject { _1["deleted_at"] }
        twice = live.group_by { _1["user_id"] }.select { |_, rows| rows.many? }.keys.to_set
        with_profile = CoachProfile.where(user_id: logins.values).pluck(:user_id).to_set

        skipped = coaches.to_h do |coach|
          login = logins[coach["user_id"]]
          [ coach["id"], if coach["deleted_at"] then "deleted_in_v1"
                         elsif login.nil? then "login_not_moved"
                         elsif twice.include?(coach["user_id"]) then "two_coach_rows_in_v1"
                         elsif with_profile.include?(login) then "profile_already_in_v2"
                         end ]
        end.compact
        kept = coaches.reject { skipped.key?(_1["id"]) }

        names = User.where(id: kept.map { logins[_1["user_id"]] }).pluck(:id, :name).to_h
        taken = Set.new
        rows = kept.map do |coach|
          user_id = logins[coach["user_id"]]
          slug = CoachProfile.free_slug(names[user_id], taken:).tap { taken << _1 }
          # v1 keeps no day for "verified": the last day the coach row changed is the nearest it has.
          { id: SecureRandom.uuid, user_id:, slug:, bio: coach["bio"].presence,
            verified_at: (coach["updated_at"] if truthy?(coach["verified"])), in_find_a_coach: !truthy?(coach["hidden"]),
            created_at: coach["created_at"], updated_at: coach["updated_at"] }
        end
        CoachProfile.insert_all!(rows) if rows.any?
        tennis = tennis_id
        CoachSport.insert_all!(kept.zip(rows).map { |coach, profile| { coach_profile_id: profile[:id], sport_id: tennis, hourly_rate_cents: rate(coach) } }) if rows.any?
        User.where(id: rows.map { _1[:user_id] }).where.not("'coach' = ANY(roles)").update_all("roles = array_append(roles, 'coach')")

        written = kept.zip(rows).to_h { |coach, profile| [ coach["id"], profile[:id] ] }
        record("coaches", written, skipped, v2_table: "coach_profiles")
        @report.add("coaches", in_v1: coaches.size, written: written.size, skipped: skipped.values.tally,
                               notes: { "no_rate" => kept.count { rate(_1).nil? },
                                        "rate_had_cents" => kept.count { truthy?(_1["rate_has_cents"]) },
                                        "stays_out_of_find_a_coach" => rows.count { !_1[:in_find_a_coach] },
                                        "hidden_from_search_v1_columns_not_as_expected" => @hidden_known ? 0 : rows.size,
                                        "verified_dated_from_last_change" => rows.count { _1[:verified_at] } }.reject { |_, n| n.zero? })
        written
      end

      # v1 schedule id => [v2 coach profile id, every day the same?]. A coach has one schedule in v1's
      # app; one with two is left out with its hours, as which one v1 used can't be told.
      def schedules(profiles)
        rows = Source.rows(SCHEDULES)
        twice = rows.group_by { _1["coach_id"] }.select { |_, list| list.many? }.keys.to_set
        skipped = rows.to_h do |row|
          [ row["id"], if !profiles.key?(row["coach_id"]) then "coach_not_moved"
                       elsif twice.include?(row["coach_id"]) then "two_schedules_in_v1"
                       end ]
        end.compact
        kept = rows.reject { skipped.key?(_1["id"]) }

        # v1's gap between lessons (0 to 30 minutes) is v2's travel time, the nearest idea it has. One that
        # isn't among v2's choices takes the next one up, or the longest: the coach couldn't save their
        # profile with any other.
        kept.group_by { _1["buffer_time_minutes"].to_i }.each do |gap, list|
          minutes = CoachProfile::TRAVEL_MINUTES.find { _1 >= gap } || CoachProfile::TRAVEL_MINUTES.last
          CoachProfile.where(id: list.map { profiles[_1["coach_id"]] }).update_all(travel_minutes: minutes) if minutes.positive?
        end

        record("schedules", kept.to_h { [ _1["id"], profiles[_1["coach_id"]] ] }, skipped, v2_table: "coach_profiles")
        @report.add("schedules", in_v1: rows.size, written: kept.size, skipped: skipped.values.tally,
                                 notes: { "gap_became_travel_time" => kept.count { _1["buffer_time_minutes"].to_i.positive? },
                                          "gap_not_a_v2_choice" => kept.count { CoachProfile::TRAVEL_MINUTES.exclude?(_1["buffer_time_minutes"].to_i) } }.reject { |_, n| n.zero? })
        kept.to_h { [ _1["id"], [ profiles[_1["coach_id"]], truthy?(_1["same_time_everyday"]) ] ] }
      end

      def hours(schedules)
        weekly = Source.rows(WEEKLY)
        daily = Source.rows(DAILY)
        blocks = Hash.new { |all, key| all[key] = [] } # [profile id, weekday] => [[starts, ends], ...]

        weekly_skipped = weekly.to_h do |row|
          profile, every_day = schedules[row["schedule_id"]]
          weekday = WEEKDAYS.index(row["weekday"].to_s.strip.downcase)&.+(1)
          span = span(row)
          reason = if profile.nil? then "schedule_left_out"
          elsif every_day then "not_used_same_time_every_day"
          elsif weekday.nil? then "weekday_not_known"
          elsif span.nil? then "crosses_midnight_in_singapore"
          end
          blocks[[ profile, weekday ]] << span unless reason
          [ row["id"], reason ]
        end.compact
        daily_skipped = daily.to_h do |row|
          profile, every_day = schedules[row["schedule_id"]]
          span = span(row)
          reason = if profile.nil? then "schedule_left_out"
          elsif !every_day then "not_used_weekly_hours"
          elsif span.nil? then "crosses_midnight_in_singapore"
          end
          (1..7).each { blocks[[ profile, _1 ]] << span } unless reason
          [ row["id"], reason ]
        end.compact

        rows = blocks.flat_map do |(profile, weekday), spans|
          self.class.join(spans).map { |starts, ends| { coach_profile_id: profile, weekday:, start_minute: starts, end_minute: ends, created_at: @now, updated_at: @now } }
        end
        WeeklyAvailability.insert_all!(rows) if rows.any?

        { "weekly_availabilities" => [ weekly, weekly_skipped ], "daily_availabilities" => [ daily, daily_skipped ] }.each do |table, (all, skipped)|
          written = all.reject { skipped.key?(_1["id"]) }.to_h { [ _1["id"], schedules[_1["schedule_id"]].first ] }
          record(table, written, skipped, v2_table: "coach_profiles")
          notes = table == "daily_availabilities" ? { "same_hours_on_all_seven_days" => written.size } : {}
          @report.add(table, in_v1: all.size, written: written.size, skipped: skipped.values.tally, notes: notes.reject { |_, n| n.zero? })
        end
      end

      # [starts, ends] in Singapore minutes, or nil when the piece is empty or runs past midnight.
      def span(row)
        starts = row["starts"].to_i
        ends = row["ends"].to_i.zero? ? DAY : row["ends"].to_i
        [ starts, ends ] if ends > starts
      end

      def blocked_dates(schedules)
        dates = Source.rows(DATES)
        slots = Source.rows(SLOTS)
        special = special_hours(schedules, dates.reject { truthy?(_1["unavailable"]) }, slots.group_by { _1["date_id"] })
        days = Hash.new { |all, profile| all[profile] = {} } # profile id => { Singapore date => [v1 ids, set_at] }
        moved = 0

        skipped = dates.to_h do |row|
          profile, = schedules[row["schedule_id"]]
          day = self.class.singapore_date(row)
          reason = if profile.nil? then "schedule_left_out"
          elsif !truthy?(row["unavailable"]) then (SPECIAL_HOURS unless special.key?(row["id"]))
          elsif day.nil? then "no_date"
          end
          unless reason || special.key?(row["id"])
            moved += 1 if day.to_s != row["date"]
            (days[profile][day] ||= [ [], row["created_at"] ])[0] << row["id"]
          end
          [ row["id"], reason ]
        end.compact

        holidays = []
        written = {}
        days.each do |profile, by_day|
          by_day.keys.sort.slice_when { |a, b| b != a + 1 }.each do |run|
            id = SecureRandom.uuid
            holidays << { id:, coach_profile_id: profile, starts_on: run.first, ends_on: run.last,
                          set_at: run.map { by_day[_1][1] }.min, created_at: @now, updated_at: @now }
            run.each { |day| by_day[day][0].each { written[_1] = id } }
          end
        end
        CoachHoliday.insert_all!(holidays) if holidays.any?

        record("specific_date_availabilities", written, skipped, v2_table: "coach_holidays")
        record("specific_date_availabilities", special, {}, v2_table: "coach_profiles")
        @report.add("specific_date_availabilities", in_v1: dates.size, written: written.size + special.size, skipped: skipped.values.tally,
                    notes: { "other_hours_on_one_date" => special.size, "day_moved_by_its_zone" => moved, "joined_with_neighbouring_days" => written.size - holidays.size }.reject { |_, n| n.zero? })

        slot_written = slots.select { special.key?(_1["date_id"]) }.to_h { [ _1["id"], special[_1["date_id"]] ] }
        slot_skipped = slots.reject { special.key?(_1["date_id"]) }.to_h { [ _1["id"], SPECIAL_HOURS ] }
        record("specific_date_availability_slots", slot_written, slot_skipped, v2_table: "coach_profiles")
        @report.add("specific_date_availability_slots", in_v1: slots.size, written: slot_written.size, skipped: slot_skipped.values.tally)
      end

      # Writes the dates with other hours than usual whose hours are clear. v1 date id => v2 coach profile id for those.
      def special_hours(schedules, dates, slots)
        rows = []
        days = dates.group_by { [ schedules[_1["schedule_id"]]&.first, self.class.singapore_date(_1) ] }
        moved = days.select { |(profile, day), _| profile && day }.each_with_object({}) do |((profile, day), all), written|
          spans = all.map { |row| slots.fetch(row["id"], []).map { span(_1) } }
          next if spans.any? { _1.empty? || _1.include?(nil) }

          rows.concat(self.class.join(spans.flatten(1)).map { |starts, ends|
            { coach_profile_id: profile, on: day, start_minute: starts, end_minute: ends, created_at: @now, updated_at: @now }
          })
          all.each { written[_1["id"]] = profile }
        end
        SingleDateHours.insert_all!(rows) if rows.any?
        moved
      end

      def rate(coach) = coach["rate_cents"].to_i.positive? ? coach["rate_cents"].to_i : nil

      # The sport row is v2's own set-up data; an empty v2 gets one.
      def tennis_id
        Sport.where("lower(name) = 'tennis'").pick(:id) ||
          Sport.insert_all!([ { name: "Tennis", created_at: @now, updated_at: @now } ], returning: :id).first["id"]
      end

      def truthy?(value) = [ true, "t", "true" ].include?(value)

      def record(v1_table, written, skipped, v2_table:)
        @records.concat(written.map { |v1_id, v2_id| { v1_table:, v1_id:, v2_table:, v2_id:, skip_reason: nil, created_at: @now } })
        @records.concat(skipped.map { |v1_id, reason| { v1_table:, v1_id:, v2_table: nil, v2_id: nil, skip_reason: reason, created_at: @now } })
      end
    end
  end
end
