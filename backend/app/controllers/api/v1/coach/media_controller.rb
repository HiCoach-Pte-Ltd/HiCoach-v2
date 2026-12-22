module Api
  module V1
    module Coach
      # The coach's photo and showcase video (Coach::Media): a link to upload a file straight to the
      # bucket, then attaching it, or taking it down.
      class MediaController < CoachController
        limit_sends only: :uploads

        rescue_from ::Requests::Refused do |e|
          status = e.code == "media_unavailable" ? :service_unavailable : e.http_status
          render_error(status, e.code, e.message)
        end
        rescue_from MediaStore::Unavailable do |e|
          Rails.error.report(e, handled: true)
          render_error(:service_unavailable, "media_unavailable", Copy.refusal("media_unavailable"))
        end

        # GET /api/v1/coach/media
        def show
          render json: media.call
        end

        # POST /api/v1/coach/media/uploads {kind, content_type, byte_size}
        def uploads
          render json: media.start_upload!(params[:kind], params[:content_type], params[:byte_size]), status: :created
        end

        # PUT /api/v1/coach/media/:kind {key}
        def attach
          render json: media.attach!(params[:kind], params[:key])
        end

        # DELETE /api/v1/coach/media/:kind
        def remove
          render json: media.remove!(params[:kind])
        end

        private

        def media = ::Coach::Media.new(coach_profile)
      end
    end
  end
end
