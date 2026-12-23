module Student
  module App
    # The app's Lessons tab, "Coming up": everything still to come in one list by date. What is booked in the
    # next 4 weeks, what waits for an answer, the weeks that were skipped, and the waiting lists. A booked
    # lesson somebody asked to move is there once, with what was asked.
    class ComingUp
      # What hicoach.app's Lessons tab says when nothing is to come (the app says the same).
      NONE_TITLE = "Nothing coming up".freeze
      NONE_LINE = "To book a lesson, choose Book on your coach's card on Home, or open your coach's link.".freeze

      # web: each card carries the hicoach.app page it opens (Cards).
      def initialize(user, now:, web: false)
        @agenda = Agenda.new(user, now: now)
        @cards = Cards.new(user, now: now, web: web)
      end

      def call = { lessons: Cards.by_date(cards) }

      private

      def cards
        @agenda.upcoming.reject { @agenda.moving?(_1) }.map { @cards.booked(_1) } + @agenda.coach_moves.map { @cards.coach_move(_1) } +
          @agenda.own_moves.map { @cards.own_move(_1) } + @agenda.open_links.map { @cards.link(_1) } +
          @agenda.other_parents_links.map { @cards.other_parents_link(_1) } +
          @agenda.requests.map { @cards.request(_1) } + @agenda.skipped_weeks.map { @cards.skipped_week(_1) } +
          @agenda.waits.map { @cards.wait(_1) }
      end
    end
  end
end
