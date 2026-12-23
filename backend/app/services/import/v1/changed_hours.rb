module Import
  module V1
    # Coaches who had other hours on a single date in v1, for the dates still to come. v2 has no place for them, so on
    # that date it offers the coach's usual weekly hours. The go or no-go check lists them (Checks), so that somebody
    # asks each coach to put it right. By v2 coach id, never a name: staff open the coach by it in the admin panel.
    #
    # A date a coach blocked whole is a holiday in v2 and isn't here, nor is a coach whose schedule didn't move (v2 has
    # no hours for them), nor a date on which v2 has the same hours.
    #
    # What a coach can do in v2: an event marked busy in the calendar they connected takes those hours alone. "Set a
    # holiday" takes the whole day, and cancels the lessons in it. Hours v1 had and v2 doesn't can't be opened for one
    # date: students can ask for a custom time then, and the coach can send a lesson link.
    module ChangedHours
      SLOTS = "SELECT specific_date_availability_id AS date_id, #{format(Coaches::MINUTES, c: 'start_time')} AS starts, " \
              "#{format(Coaches::MINUTES, c: 'end_time')} AS ends FROM specific_date_availability_slots ORDER BY id".freeze

      # A line for each coach and date, the nearest first. A row with no date comes last: when it is can't be told.
      def self.lines(today)
        left = V1Import.where(v1_table: "specific_date_availabilities", skip_reason: Coaches::SPECIAL_HOURS).pluck(:v1_id).to_set
        coaches = V1Import.where(v1_table: "schedules", v2_table: "coach_profiles").pluck(:v1_id, :v2_id).to_h
        slots = Source.rows(SLOTS).group_by { _1["date_id"] }

        rows = Source.rows(Coaches::DATES).select { left.include?(_1["id"]) && coaches.key?(_1["schedule_id"]) }
        days = rows.group_by { [ Coaches.singapore_date(_1), coaches[_1["schedule_id"]] ] }.select { |(date, _), _| date.nil? || date >= today }
        days.sort_by { |(date, coach), _| [ date ? 0 : 1, date.to_s, coach ] }.filter_map do |(date, coach), all|
          before = Coaches.join(all.flat_map { slots.fetch(_1["id"], []) }.map { span(_1) })
          now = date && hours_in_v2(coach, date)
          next if before == now

          "v2 coach #{coach}, #{date ? "#{Copy.day(date)} #{date.year}" : 'a date v1 does not give'}: #{words(before)} in v1" \
            "#{", #{words(now)} in v2" if now}#{'. v1 does not say whether the day was blocked' if all.any? { _1['unavailable'].nil? }}"
        end
      end

      # Hours that end at or after midnight count on past it.
      def self.span(slot)
        starts, ends = slot.values_at("starts", "ends").map(&:to_i)
        [ starts, ends > starts ? ends : ends + Coaches::DAY ]
      end

      def self.hours_in_v2(coach, date)
        return [] if CoachHoliday.where(coach_profile_id: coach).where("starts_on <= :date AND ends_on >= :date", date:).exists?

        WeeklyAvailability.where(coach_profile_id: coach, weekday: date.cwday).order(:start_minute).pluck(:start_minute, :end_minute)
      end

      def self.words(spans)
        midnight = Date.new(2026, 1, 1).in_time_zone
        spans.map { |starts, ends| Copy.times(midnight + starts.minutes, midnight + ends.minutes) }.to_sentence.presence || "no hours"
      end
      private_class_method :span, :hours_in_v2, :words
    end
  end
end
