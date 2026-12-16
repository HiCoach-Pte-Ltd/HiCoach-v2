module Api
  module V1
    module Coach
      # The students a coach invites to their booking page.
      class InvitedStudentsController < CoachController
        # GET /api/v1/coach/invited_students
        def index
          render json: list.call
        end

        # POST /api/v1/coach/invited_students {name, mobile}
        def create
          list.add!(name: text_param(:name), mobile: text_param(:mobile))
          render json: list.call, status: :created
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # POST /api/v1/coach/invited_students/:id/sent: the coach sent the WhatsApp message.
        def sent
          list.sent!(params[:id])
          render json: list.call
        rescue ::Requests::Refused => e
          render_error :not_found, e.code, e.message
        end

        # DELETE /api/v1/coach/invited_students/:id
        def destroy
          list.remove!(params[:id])
          head :no_content
        rescue ::Requests::Refused => e
          render_error :not_found, e.code, e.message
        end

        private

        def list = ::Coach::InviteList.new(coach_profile, now: Time.current)
      end
    end
  end
end
