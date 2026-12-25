module Student
  module App
    # "Payments" in the app: hicoach.app/account/payments (PaymentHistory) as JSON, every sentence as that page has it.
    class PaymentsScreen
      PATH = "/api/v1/student/payments".freeze
      # The app has no printing of its own.
      PRINT = "To print or save this, open hicoach.app/account/payments on a computer.".freeze

      # The Account tab's row. No row while payments are off, as for "Your card".
      def self.row = ({ label: PaymentHistory::TITLE, line: nil, api_path: PATH } if Payments.on?)

      def initialize(user, year: nil)
        @history = PaymentHistory.new(user, year: year)
      end

      def call
        { title: PaymentHistory::TITLE, payer_line: @history.payer_line, hint: PaymentHistory::HINT, none_line: @history.none_line,
          old_app_line: @history.old_app_line, print_line: (PRINT unless @history.none_line), year: @history.year, other_years: @history.other_years,
          months: @history.months.map { month(_1) } }
      end

      private

      def month(month)
        { name: month.name, total_line: month.total_line, ways_line: month.ways_line, names_line: month.names_line,
          payments: month.rows.map { { day: _1.day, title: _1.title, who: _1.who, lines: _1.lines, amount: _1.amount } } }
      end
    end
  end
end
