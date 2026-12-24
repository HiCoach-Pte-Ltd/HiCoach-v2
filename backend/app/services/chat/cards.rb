module Chat
  # A message that is a card (spec, "Chat, 8 Dec 2026"), as a screen draws it:
  #   kind         "lesson" or "booking_page"
  #   title        "Chloe's serve" / "Book a lesson with Daniel"
  #   lines        what sits under the title: "For Chloe" when the lesson is a child's, its time, place and price (none once a booked lesson is cancelled: its page
  #                says what became of the money), or the page's address
  #   status       a lesson card's state: "open" (the student can still confirm), "confirmed" or
  #                "closed"; nil on a booking page card
  #   status_line  "Waiting for Lisa to confirm", "Confirmed", "Declined" (the student declined it, status
  #                "closed"), "Cancelled" (it had been confirmed, status "closed") or "No longer open"; nil when the
  #                reader is the one to confirm (they get the button) and on a booking page card
  #   lesson_id    the lesson the coach's app opens from the card (the coach's side only)
  #   url          the lesson link, where the student confirms, or the booking page
  module Cards
    # The line the chat list shows for a card.
    def self.preview(card, link: nil, now: Time.current)
      card == "lesson" ? "Lesson: #{LessonLinks::Page.new(link, nil, now: now).when_line}" : "Booking page"
    end

    # viewer: "coach" or "student". nil for a plain message.
    def self.json(message, conversation, viewer:, now:)
      case message.card
      when "lesson" then lesson(message.lesson_link, conversation, viewer, now)
      when "booking_page" then booking_page(conversation.coach_profile)
      end
    end

    def self.booking_page(coach)
      { kind: "booking_page", title: "Book a lesson with #{Copy.first_name(coach.user.name)}",
        lines: [ WebAddress.shown(coach.booking_page_url) ], status: nil, status_line: nil, lesson_id: nil,
        url: coach.booking_page_url }
    end

    def self.lesson(link, conversation, viewer, now)
      lesson = link&.first_lesson
      return gone unless lesson

      page = LessonLinks::Page.new(link, conversation.person, now: now)
      status = status_of(page.state)
      { kind: "lesson", title: Coach::LessonDetailLines.title(lesson),
        lines: [ for_child(link, lesson, conversation), page.when_line, place(link, lesson, conversation, viewer), (page.price_line unless page.cancelled_once_booked?) ].compact,
        status: status, status_line: closed_line(page) || status_line(status, conversation, viewer),
        lesson_id: (lesson.id if viewer == "coach"), url: link.url }
    end

    # The lesson was deleted: the card stays in the chat.
    def self.gone
      { kind: "lesson", title: "Lesson", lines: [], status: "closed", status_line: "No longer open", lesson_id: nil, url: nil }
    end

    def self.status_of(state)
      case state
      when :waiting then "open"
      when :confirmed, :booked then "confirmed"
      else "closed"
      end
    end

    def self.closed_line(page)
      if page.state == :declined then "Declined"
      elsif page.cancelled_once_booked? then "Cancelled"
      end
    end

    def self.status_line(status, conversation, viewer)
      case status
      when "open" then ("Waiting for #{Copy.first_name(conversation.person.name)} to confirm" if viewer == "coach")
      when "confirmed" then "Confirmed"
      else "No longer open"
      end
    end

    # nil for the person in the chat's own lesson, and when the title already says the name ("Chloe's serve"). A child
    # the parent hasn't named yet is "For a child".
    def self.for_child(link, lesson, conversation)
      learner = lesson.learner
      return if learner.user_id == conversation.person_id
      return ("For a child" if link.for_child) if learner.name == LessonLinks::Create::NEW_STUDENT

      "For #{learner.name}" unless lesson.title&.match?(/\b#{Regexp.escape(Copy.first_name(learner.name))}\b/i)
    end

    def self.place(link, lesson, conversation, viewer)
      return lesson.location_name if lesson.location_name
      return nil unless link.place_chosen_by == "student"

      viewer == "coach" ? "#{Copy.first_name(conversation.person.name)} chooses the place".upcase_first : "You choose the place"
    end

    private_class_method :booking_page, :lesson, :gone, :status_of, :closed_line, :status_line, :for_child, :place
  end
end
