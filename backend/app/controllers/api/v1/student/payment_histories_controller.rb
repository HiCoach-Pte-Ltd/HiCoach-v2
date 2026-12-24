module Api
  module V1
    module Student
      # "Payments": what the login paid and what came back, as hicoach.app/account/payments.
      class PaymentHistoriesController < StudentController
        # GET /api/v1/student/payments {year}
        def show = render(json: ::Student::App::PaymentsScreen.new(current_user, year: params[:year]).call)
      end
    end
  end
end
