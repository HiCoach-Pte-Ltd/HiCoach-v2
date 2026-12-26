module Emails
  # The emailed reminder that HiCoach can't charge the person's saved card any more (Payments::CardStopped; Urgent says
  # who gets it): each booking that is lost without a new card, and by when.
  class UrgentCard
    # A weekly lesson can have months of dates ahead: these are named, the rest are counted.
    NAMED = 3

    # They have a card again, or nothing booked needs one any more.
    def self.settled?(notification, now)
      Payments::PlaceHold.card_for(notification.user).present? || new(notification).needing(now).empty?
    end

    def initialize(notification)
      @notification = notification
      @data = notification.data
    end

    def message
      bookings = needing(Time.current).presence || all
      return if bookings.empty? # None of it is on record any more.

      first = bookings.first
      card = "HiCoach can't charge your card any more (#{@data.fetch('card')})."
      Message.new(subject: "Add a new card to keep #{bookings.one? ? first.short : "#{bookings.size} bookings"}",
                  lines: bookings.one? ? [ card, "Add a new one by #{first.by}, or #{first.lost}." ] : [ card, *several(bookings) ],
                  button: "Add a new card", url: WebAddress.url("account/card"))
    end

    # The bookings that still have no money held or taken for them. By when is read as the email leaves: it can wait a day, and
    # the lesson can have moved. Not one whose time has passed: what it says is lost then isn't, or is already.
    def needing(now)
      all.select do |booking|
        next if booking.deadline <= now
        next Urgent.needs_money?(booking.lesson, now) if booking.lesson

        UrgentClass.needs_money?(booking.place, now)
      end
    end

    private

    Booking = Data.define(:lesson, :place, :short, :deadline, :lost) do
      def by = Copy.day_time(deadline)
    end

    # Those of the notice that are still on record.
    def all
      @all ||= @data.fetch("bookings").filter_map do |booking|
        if (lesson = Lesson.find_by(id: booking["lesson_id"])) then lesson_booking(lesson, Payments::PlaceHold.deadline(lesson))
        elsif (place = GroupClassPlace.find_by(id: booking["place_id"])) then place_booking(place, Payments::ClassHold.deadline(place.group_class))
        end
      end
    end

    def lesson_booking(lesson, deadline)
      whose = Emails.whose(lesson.learner, @notification.user)
      coach = Copy.first_name(lesson.coach_profile.user.name)
      Booking.new(lesson: lesson, place: nil, deadline: deadline, short: "#{whose} lesson on #{Copy.day(lesson.starts_at)}",
                  lost: "#{whose} lesson with #{coach} on #{Copy.day_time(lesson.starts_at)} is cancelled")
    end

    def place_booking(place, deadline)
      whose = Emails.whose(place.learner, @notification.user)
      group_class = place.group_class
      coach = Copy.first_name(group_class.coach_profile.user.name)
      Booking.new(lesson: nil, place: place, deadline: deadline, short: "#{whose} place in the class on #{Copy.day(group_class.starts_at)}",
                  lost: "#{whose} place in #{group_class.shown_title} with #{coach} on #{Copy.day_time(group_class.starts_at)} is given up")
    end

    def several(bookings)
      more = bookings.size - NAMED
      [ "These bookings need a new one:",
        *bookings.first(NAMED).map { "#{_1.lost.upcase_first} if there is no card by #{_1.by}." },
        ("#{more} later #{more == 1 ? 'booking needs' : 'bookings need'} it too." if more.positive?) ].compact
    end
  end
end
