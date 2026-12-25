module Emails
  # One email to a student about a coach's price change (spec, "Price rises by email", 11 Dec 2026),
  # on top of the notices in the app, however many of their lessons it touches: a rise, a weekly
  # lesson whose price the coach kept, and a rise that is off again. A drop alone is not emailed.
  #
  # It goes to the person paying, unless they stopped reminder emails.
  class PriceChange
    # A price_drop is emailed only when it takes back a rise the student was told of.
    def self.news?(notification)
      case notification.kind
      when "price_rise", "price_rise_cancelled", "rate_rise_for_new_bookings", "price_rise_kept" then true
      when "price_drop" then notification.data["cancelled_rate_cents"].present?
      else false
      end
    end

    # Queues the emails for the notices one change recorded, one for each person. A fault here never
    # stops the change.
    def self.send_for(coach_profile, sport, notifications)
      notifications.select { news?(_1) && Emails.reminds?(_1.user) }.group_by(&:user).each_value do |notices|
        # After the change is saved for good: the mail is written by another process.
        ActiveRecord.after_all_transactions_commit { queue(coach_profile, sport, notices) }
      end
    rescue StandardError => e
      not_queued(coach_profile, e)
    end

    # The notices that still say how things stand when the email's turn comes, which can be hours later. A later change
    # to the same weekly lesson has an email of its own; a rate for new bookings that went down again has none.
    def self.still_true(coach_profile, sport, notifications)
      rate = coach_profile.coach_sports.find_by(sport: sport)&.hourly_rate_cents
      notifications.select do |notice|
        series = notice.recurring_series
        new_rate = notice.data[series ? "new_booking_rate_cents" : "rate_cents"]
        next false if new_rate && new_rate != rate
        next false if series && %w[declined cancelled ended].include?(series.status)

        later = Notification.where(user_id: notice.user_id, recurring_series_id: series&.id).where("created_at > ?", notice.created_at)
        series ? later.none? { news?(_1) } : later.where(kind: notice.kind).none? { _1.data["sport_id"] == sport.id }
      end
    end

    # The email first and the note that it went after it, as Urgent.deliver does.
    # shortcut: one that couldn't be queued is only reported. Missed doesn't send it later: the coach can have changed the
    # price again by then, so it would first have to be checked against that. Do both if this is ever reported.
    def self.queue(coach_profile, sport, notices)
      ReminderMailer.price_change(coach_profile, sport, notices).deliver_later
      Notification.where(id: notices.map(&:id)).update_all(emailed_at: Time.current)
    rescue StandardError => e
      not_queued(coach_profile, e)
    end

    def self.not_queued(coach_profile, error)
      Rails.error.report(error, handled: true, context: { price_email_not_queued: "Coach #{coach_profile.id}" })
    end
    private_class_method :queue, :not_queued

    # Said after the weekly lessons', as "Other lessons".
    BOOKED = "rate_rise_for_new_bookings".freeze

    def initialize(coach_profile, sport, notifications)
      @coach = Copy.first_name(coach_profile.user.name)
      @sport = sport.name.downcase
      @notices = notifications
    end

    def message
      Message.new(subject: subject, lines: [ new_bookings, *(@notices - of(BOOKED) + of(BOOKED)).map { line(_1) }, cancel_free ].compact,
                  button: "See your lessons", url: WebAddress.url("lessons"))
    end

    private

    def of(kind) = @notices.select { _1.kind == kind }

    def subject
      return "#{@coach}'s price for #{@sport} is going up" if of("price_rise").any?
      return "#{@coach}'s rate for #{@sport} has gone up" if new_booking_rates

      "#{@coach}'s price rise for #{@sport} is off"
    end

    # The old and new rates for new bookings, when the student is told of them.
    def new_booking_rates
      if (kept = of("price_rise_kept").first) then kept.data.values_at("previous_new_booking_rate_cents", "new_booking_rate_cents")
      elsif (booked = of(BOOKED).first) then booked.data.values_at("previous_rate_cents", "rate_cents")
      end
    end

    def new_bookings
      return unless new_booking_rates

      from, to = new_booking_rates.map { Prices::Lines.rate(_1) }
      "#{@coach}'s rate for #{@sport} is now #{to} for new bookings. It was #{from}."
    end

    def line(notice)
      data = notice.data
      rate = Prices::Lines.rate(data.fetch("rate_cents"))
      off = "The rise to #{Prices::Lines.rate(data['cancelled_rate_cents'])} we told you about is off." if data["cancelled_rate_cents"]
      case notice.kind
      when BOOKED then "#{@notices.one? ? 'Lessons' : 'Other lessons'} you've already booked or asked for keep their price."
      when "price_rise"
        [ off, "#{weekly(notice).upcase_first} goes up from #{Prices::Lines.rate(data.fetch('previous_rate_cents'))} to #{rate} " \
               "from #{date(data.fetch('starts_on'))}." ].compact.join(" ")
      when "price_drop" then "#{off} #{weekly(notice).upcase_first} goes down to #{rate} from the next lesson."
      when "price_rise_cancelled" then "#{off} #{weekly(notice).upcase_first} stays at #{rate}."
      when "price_rise_kept" then kept(notice, rate)
      end
    end

    # A rise told of earlier that is still to come is given instead of saying the price is kept.
    def kept(notice, rate)
      next_rate, starts_on = notice.data.values_at("next_rate_cents", "next_rate_on")
      return "#{@coach} has kept #{weekly(notice)} at #{rate}." unless next_rate

      "#{weekly(notice).upcase_first} still goes up to #{Prices::Lines.rate(next_rate)} from #{date(starts_on)}, as we told you before."
    end

    def cancel_free
      return if of("price_rise").empty?

      "If you don't want the new price, you can cancel your weekly lessons free. Only a lesson already inside " \
        "#{@coach}'s cancellation window is still charged."
    end

    # "your weekly lesson on Mondays at 7:00 pm", or "Chloe's weekly lesson on…" for a parent.
    def weekly(notice)
      series = notice.recurring_series
      "#{Emails.whose(series.learner, notice.user)} weekly lesson on #{Prices::Lines.series_when(series)}"
    end

    def date(iso) = Copy.day(Date.iso8601(iso))
  end
end
