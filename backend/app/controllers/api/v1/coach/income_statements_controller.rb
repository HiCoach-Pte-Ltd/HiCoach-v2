module Api
  module V1
    module Coach
      # The yearly income statement on "Earnings" (Coach::IncomeStatement). year: one of `years`;
      # anything else is this year.
      class IncomeStatementsController < CoachController
        # GET /api/v1/coach/income_statement?year=2026
        def show
          render json: statement.call
        end

        # GET /api/v1/coach/income_statement/file?year=2026&kind=pdf (or csv, the spreadsheet)
        def file
          name = "HiCoach income statement #{statement.year}"
          if params[:kind] == "csv"
            send_data statement.to_csv, filename: "#{name}.csv", type: "text/csv"
          else
            send_data ::Coach::IncomeStatementPdf.new(statement).render, filename: "#{name}.pdf", type: "application/pdf"
          end
        end

        private

        def statement = @statement ||= ::Coach::IncomeStatement.new(coach_profile, year: params[:year])
      end
    end
  end
end
