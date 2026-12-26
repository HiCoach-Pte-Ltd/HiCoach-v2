module Api
  module V1
    module Coach
      # The pictures of the coach's ID (Coach::IdPictures): what to send, an upload link for each side, and sending them.
      # The coach can't open them again.
      class IdChecksController < CoachController
        limit_sends only: :start_file

        rescue_from ::Requests::Refused do |e|
          render_error(e.code == "media_unavailable" ? :service_unavailable : e.http_status, e.code, e.message)
        end
        rescue_from MediaStore::Unavailable do |e|
          Rails.error.report(e, handled: true)
          render_error(:service_unavailable, "media_unavailable", Copy.refusal("media_unavailable"))
        end

        # GET /api/v1/coach/id_check
        def show
          render json: pictures.call
        end

        # POST /api/v1/coach/id_check/files {side, content_type, byte_size}
        def start_file
          render json: pictures.start!(side: params[:side], content_type: params[:content_type], byte_size: params[:byte_size]), status: :created
        end

        # PUT /api/v1/coach/id_check {file_ids}
        def update
          render json: pictures.send!(params[:file_ids])
        end

        private

        def pictures = ::Coach::IdPictures.new(coach_profile)
      end
    end
  end
end
