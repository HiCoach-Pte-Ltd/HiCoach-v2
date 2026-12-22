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
        { first_name: Copy.first_name(@user.name), today: Copy.day(@now), to_pay: CardPage.on_home(@user, now: @now),
          to_approve: to_approve, expired_card: web_home.expired_card, next_lesson: @agenda.next_up&.then { @cards.booked(_1) },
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

      # hicoach.app's Home, for what both say the same way.
      def web_home = @web_home ||= Student::Home.new(@user, now: @now)

      # The payments their bank wants to approve with them, each with the approval screen it opens (the payments
      # API), as hicoach.app's Home lists them; nil with none.
      def to_approve
        approvals = web_home.to_approve
        return if approvals.empty?

        { title: web_home.to_approve_title,
          payments: approvals.map { { line: _1.home_line, approve: { label: LessonPage::APPROVE_LABEL, api_path: PaymentScreen.path(_1.lesson) } } } }
      end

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
            credit_lines: @agenda.credit_lines(coach), packages: packages(coach), closed_line: (Copy.refusal("coach_off") unless ::Identity::Access.bookable?(coach)),
            # shortcut: three small queries a coach card, as on hicoach.app's Home; batch them if a family ever has many coaches.
            review: self.class.review(ReviewPage.link(@user, coach, now: @now), coach) }
        end
      end

      def packages(coach)
        return if web_home.renewals(coach).empty?

        { label: PackagesScreen::TITLE, api_path: PackagesScreen::PATH }
      end
    end
  end
end
