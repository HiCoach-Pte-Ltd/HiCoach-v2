module Fees
  # Staff change the fee here, and call a change off (spec, "Changing the fee"). Nothing else writes a Fee
  # row after the first, and nothing ever changes one's numbers: the rows are the log.
  #
  # Decided by Joshua, 21 Dec 2026: the staff who approve payouts change the fee, a new fee reaches only
  # what is booked after it, and every change is logged. The limits here are Claude's choice, 22 Dec 2026,
  # until Joshua says otherwise:
  # - a start day at least NOTICE_DAYS ahead, in Singapore time, so every coach has that long to read it;
  # - one change coming at a time: a second is refused until the first has started or is cancelled;
  # - a percentage from 0% to 20% and each amount from S$0 to S$10, so a slip of the hand can't go far;
  # - a change is cancelled until CANCEL_UNTIL before it starts. Later, the way back is a new change.
  # Every coach is told of both (Fees::Told).
  module Change
    APPROVERS_ONLY = "Only staff named to approve payouts can change the fee.".freeze
    NOTICE_DAYS = 14
    MOST_PERCENT_HUNDREDTHS = 2_000
    MOST_AMOUNT_CENTS = 1_000
    # So no booking made at the stroke of midnight can take a fee that is cancelled in the same moment.
    CANCEL_UNTIL = 1.hour
    ZONE = "Asia/Singapore".freeze

    # The change as staff typed it, checked and not saved: what the page asks them to confirm.
    def self.read(staff:, percent:, flat:, package_flat:, package_hour:, starts_on:, now: Time.current)
      approver!(staff)
      fee = Fee.new(percent_hundredths: hundredths(percent), flat_cents: cents(flat, "amount for each payment", :flat),
                    package_flat_cents: cents(package_flat, "amount for a package", :package_flat),
                    package_hour_cents: cents(package_hour, "amount for each hour of a package", :package_hour),
                    starts_at: start(starts_on, now), entered_by: staff)
      raise Admin::Refused, "A change is already coming. Cancel it before you enter another." if Fees.coming(now)
      raise Admin::Refused, "Those four numbers are the fee already." if numbers(fee) == numbers(Fees.now)

      fee
    end

    # Saves the change and tells every coach.
    def self.enter!(now: Time.current, **typed)
      fee = read(now: now, **typed)
      Fee.transaction do
        # One at a time: two staff saving at once wait here, and the second finds the first's change.
        Fees.first.lock!
        raise Admin::Refused, "A change is already coming. Cancel it before you enter another." if Fees.coming(now)

        fee.save!
      end
      Told.queue(fee, "fee_change")
      fee
    end

    # Calls off a change that hasn't started. The row stays, with who cancelled it and when.
    def self.cancel!(fee, staff:, now: Time.current)
      approver!(staff)
      Fee.transaction do
        fee.lock!
        raise Admin::Refused, "That change is already cancelled." if fee.cancelled?
        raise Admin::Refused, "That fee has started, so it can't be cancelled. Enter a new change." if fee.starts_at <= now
        if fee.starts_at <= now + CANCEL_UNTIL
          raise Admin::Refused, "That change starts within the hour, so it can't be cancelled. Enter a new change after it starts."
        end

        fee.update!(cancelled_at: now, cancelled_by: staff)
      end
      Told.queue(fee, "fee_change_cancelled")
      fee
    end

    # The first day a change entered now can start.
    def self.earliest_day(now = Time.current) = now.in_time_zone(ZONE).to_date + NOTICE_DAYS

    def self.approver!(staff)
      raise Admin::Refused, APPROVERS_ONLY unless StaffMember.approves_payouts?(staff)
    end

    def self.numbers(fee) = fee.attributes.values_at(*FIRST.keys.map(&:to_s))

    # "3.6" -> 360, "4" -> 400, "3.65" -> 365.
    def self.hundredths(typed)
      match = /\A(\d{1,2})(?:\.(\d{1,2}))?\z/.match(typed.to_s.strip)
      value = match && match[1].to_i * 100 + match[2].to_s.ljust(2, "0").to_i
      return value if value&.<=(MOST_PERCENT_HUNDREDTHS)

      raise Admin::Refused.new("The percentage is from 0 to #{MOST_PERCENT_HUNDREDTHS / 100}, with up to 2 decimal places, like 3.6.", field: :percent)
    end

    # "1" -> 100, "0.50" -> 50, "0.5" -> 50.
    def self.cents(typed, name, field)
      match = /\A(\d{1,2})(?:\.(\d{1,2}))?\z/.match(typed.to_s.strip)
      value = match && match[1].to_i * 100 + match[2].to_s.ljust(2, "0").to_i
      return value if value&.<=(MOST_AMOUNT_CENTS)

      raise Admin::Refused.new("The #{name} is in dollars from 0 to #{MOST_AMOUNT_CENTS / 100}, like 1 or 0.50.", field: field)
    end

    # The start of the day staff picked, in Singapore.
    def self.start(typed, now)
      raise Date::Error unless typed.to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/)

      day = Date.iso8601(typed.to_s)
      earliest = earliest_day(now)
      raise Admin::Refused.new("The start day is #{earliest.strftime('%a %-d %b %Y')} or later: #{NOTICE_DAYS} days from today.", field: :starts_on) if day < earliest

      day.in_time_zone(ZONE)
    rescue Date::Error
      raise Admin::Refused.new("Pick the start day again.", field: :starts_on)
    end
    private_class_method :approver!, :numbers, :hundredths, :cents, :start
  end
end
