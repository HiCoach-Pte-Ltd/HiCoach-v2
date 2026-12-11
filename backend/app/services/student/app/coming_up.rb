module Student
  module App
    # The app's Lessons tab, "Coming up": everything still to come in one list by date. What is booked in the
    # next 4 weeks, what waits for an answer, the weeks that were skipped, and the waiting lists. A booked
    # lesson somebody asked to move is there once, with what was asked.
    class ComingUp
      def initialize(user, now:)
        @agenda = Agenda.new(user, now: now)
        @cards = Cards.new(user, now: now)
      end

      def call = { lessons: Cards.by_date(cards) }

      private

      def cards
        moves = @agenda.coach_moves + @agenda.own_moves
        booked = @agenda.upcoming.reject { |record| moves.any? { _1.lesson_id == record.id } }
        booked.map { @cards.booked(_1) } + @agenda.coach_moves.map { @cards.coach_move(_1) } +
          @agenda.own_moves.map { @cards.own_move(_1) } + @agenda.open_links.map { @cards.link(_1) } +
          @agenda.requests.map { @cards.request(_1) } + @agenda.skipped_weeks.map { @cards.skipped_week(_1) } +
          @agenda.waits.map { @cards.wait(_1) }
      end
    end
  end
end
