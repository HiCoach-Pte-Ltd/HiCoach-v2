module Student
  module App
    # The app's student Home (spec, "Student screens in the phone app"): the next lesson, what waits for the
    # family, what waits for their coach, each coach with the credit they have left, and the chat messages
    # the person hasn't read, for the Messages tab's number (as the coach's Home gives it).
    class Home
      def initialize(user, now:)
        @user = user
        @now = now
        @agenda = Agenda.new(user, now: now)
        @cards = Cards.new(user, now: now)
      end

      # "Rate Daniel" or "Change your review" (ReviewPage.link), with the coach whose rate screen it opens;
      # nil while the login can't rate them. A lesson's screen and Home's coach cards say it the same way.
      def self.review(link, coach) = link && { label: link.label, slug: coach.slug }

      def call
        { first_name: Copy.first_name(@user.name), today: Copy.day(@now),
          next_lesson: @agenda.upcoming.first&.then { @cards.booked(_1) },
          waiting_for_you: waiting_for_you, waiting_for_coach: waiting_for_coach, coaches: coaches,
          unread_messages: Chat::Unread.total_for_person(@user), find_coach: find_coach }
      end

      # "No lessons yet" with the "Find a coach" button, for someone with no coach at all (Student::Home.find_coach?);
      # nil for everyone else, who finds it under Account.
      def find_coach
        return unless Student::Home.find_coach?(@user)

        { title: Student::Home::NEW_TITLE, line: Student::Home::FIND_LINE, button: Explore::Words::TITLE }
      end

      private

      def waiting_for_you
        Cards.by_date(@agenda.disagreements.map { @cards.disagreement(_1) } + @agenda.open_links.map { @cards.link(_1) } +
                      @agenda.coach_moves.map { @cards.coach_move(_1) })
      end

      def waiting_for_coach
        Cards.by_date(@agenda.requests.map { @cards.request(_1) } + @agenda.own_moves.map { @cards.own_move(_1) })
      end

      # slug: the coach's address, hicoach.app/daniel-reyes. closed_line: nil, or what to say in place
      # of "Book" for a coach who can't be booked now (their credit lines still show). packages: the link to
      # "Your packages" while the login has a package with them whose auto-renew can be switched, as hicoach.app's
      # coach card has the switch; else nil.
      def coaches
        @agenda.coaches.map do |coach|
          name = coach.user.name
          { id: coach.id, slug: coach.slug, name: name, first_name: Copy.first_name(name), photo_url: coach.photo_link,
            credit_lines: credit_lines(coach), packages: packages(coach), closed_line: (Copy.refusal("coach_off") unless ::Identity::Access.bookable?(coach)),
            # shortcut: three small queries a coach card, as on hicoach.app's Home; batch them if a family ever has many coaches.
            review: self.class.review(ReviewPage.link(@user, coach, now: @now), coach) }
        end
      end

      def packages(coach)
        return if (@web_home ||= Student::Home.new(@user, now: @now)).renewals(coach).empty?

        { label: PackagesScreen::TITLE, api_path: PackagesScreen::PATH }
      end

      # "3 h of credit until 1 Oct 2027"; with credit in more than one sport each names its own.
      def credit_lines(coach)
        credit = @agenda.credit(coach)
        credit.map { |sport_name, balance| Credits.short_line(balance, sport_name: (sport_name if credit.many?), now: @now) }
      end
    end
  end
end
