module Admin
  # Staff extend one batch of credit's expiry (spec, "Charging and credits", decided by Joshua on
  # 9 Dec 2026). The new date is after the current one and at most a year from today, and only
  # credit that hasn't expired can be extended: once a "Paid per lesson" package's credit has
  # expired, the coach has been paid for it (Packages::Earn.expired), so bringing it back would pay
  # them twice. No money moves. The payer is told (credit_extended); the coach isn't.
  class ExtendCredit
    LONGEST = 1.year

    def self.call(batch, to:, reason:, by:, now:) = new(batch, to: to, reason: reason, by: by, now: now).call

    def initialize(batch, to:, reason:, by:, now:)
      @batch = batch
      @to = to
      @reason = reason.to_s.strip
      @by = by
      @now = now
    end

    def call
      today = Credits.today(@now)
      raise Refused.new("Write why the credit is extended.", field: :reason) if @reason.empty?
      raise Refused.new("Pick the new last day.", field: :expires_on) if @to.nil?

      extension = @batch.with_lock do
        was = @batch.expires_on
        if was < today
          raise Refused, "This credit expired on #{long(was)}, so it can't be extended: " \
                         "the coach may already have been paid for it."
        end
        raise Refused, "It was given up when the account was closed, so it can't be extended." if @batch.given_up_at
        raise Refused.new("Pick a day after #{long(was)}.", field: :expires_on) unless @to > was
        raise Refused.new("Pick a day no later than #{long(today + LONGEST)}.", field: :expires_on) if @to > today + LONGEST

        @batch.update!(expires_on: @to)
        @batch.credit_extensions.create!(staff: @by, previous_expires_on: was, expires_on: @to, reason: @reason)
      end
      Credits::TopUp.soon(@batch)
      Notify.record(user: @batch.payer, kind: "credit_extended",
                    data: { coach_name: @batch.coach_profile.user.name, sport_name: @batch.sport.name,
                            minutes_left: @batch.left_minutes, expires_on: @to.iso8601,
                            previous_expires_on: extension.previous_expires_on.iso8601 })
      extension
    end

    private

    def long(date) = date.strftime("%a %-d %b %Y")
  end
end
