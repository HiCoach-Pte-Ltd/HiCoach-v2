module Student
  module App
    # The app's student Home (spec, "Student screens in the phone app"): the next lesson, what waits for the
    # family, what waits for their coach, a few lessons after the next one, each coach with the credit they have left, and the chat messages
    # the person hasn't read, for the Messages tab's number (as the coach's Home gives it).
    class Home
      # How many lessons after the next one it lists; the Lessons tab has them all.
      COMING_UP = 3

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
          waiting_for_you: waiting_for_you, waiting_for_coach: waiting_for_coach,
          coming_up: @agenda.later.first(COMING_UP).map { @cards.booked(_1) }, coaches: coaches,
          unread_messages: Chat::Unread.total_for_person(@user), find_coach: find_coach }
      end

      # "No lessons yet" or "Daniel is no longer on HiCoach", with the "Find a coach" button; nil for someone with a
      # coach, who finds it under Account.
      def find_coach = Student::Home.find_coach(@user, now: @now)

      private

      # hicoach.app's Home, for what both say the same way.
      def web_home = @web_home ||= Student::Home.new(@user, now: @now)

      # The payments their bank wants to approve with them, or whose hold was lost, each with the approval screen it
      # opens (the payments API), as hicoach.app's Home lists them; nil with none.
      def to_approve
        approvals = web_home.to_approve
        return if approvals.empty?

        { title: web_home.to_approve_title,
          payments: approvals.map { { line: _1.home_line, approve: { label: web_home.approve_label(_1), api_path: PaymentScreen.path(_1.lesson) } } } }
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
      # coach card has the switch, or whose payment the bank took back; else nil.
      def coaches
        found = @agenda.coaches
        reviews = ReviewPage.links(@user, found, now: @now)
        found.map do |coach|
          name = coach.user.name
          { id: coach.id, slug: coach.slug, name: name, first_name: Copy.first_name(name), photo_url: coach.photo_link,
            credit_lines: @agenda.coach_credit_lines(coach), packages: packages(coach), closed_line: (Copy.refusal("coach_off") unless ::Identity::Access.bookable?(coach)),
            review: self.class.review(reviews[coach.id], coach) }
        end
      end

      def packages(coach)
        return unless web_home.renewals?(coach) || packages_screen.taken?(coach)

        { label: PackagesScreen::TITLE, api_path: PackagesScreen::PATH }
      end

      def packages_screen = @packages_screen ||= PackagesScreen.new(@user, now: @now)
    end
  end
end
