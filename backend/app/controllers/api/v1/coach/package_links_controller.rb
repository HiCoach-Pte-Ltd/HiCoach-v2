module Api
  module V1
    module Coach
      # The coach sends one of their packages as a link (spec, "Payment links"), and cancels a link
      # nobody has bought through. The links sent are listed with the packages (GET packages).
      class PackageLinksController < CoachController
        rescue_from ::Requests::Refused do |e|
          e.code == "not_found" ? render_error(:not_found, e.code, e.message) : render_error(e.http_status, e.code, e.message)
        end

        # POST /api/v1/coach/package_links {package_id, student: {new: true} or {learner_id, payer_id}}
        def create
          render json: { link: links.create!(params) }, status: :created
        end

        # DELETE /api/v1/coach/package_links/:id
        def destroy
          links.cancel!(params[:id])
          render json: ::Coach::Packages.new(coach_profile).call
        end

        private

        def links = ::Coach::PackageLinks.new(coach_profile)
      end
    end
  end
end
