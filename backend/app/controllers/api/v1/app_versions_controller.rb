module Api
  module V1
    # GET /api/v1/app_version?platform=ios&version=2.0.0: whether this app must be updated before it can be
    # used, with the words of the app's "Update required" screen (AppVersion). No sign-in: the app asks when
    # it starts, signed in or not. No count of requests either, as for signing in: the answer is one read
    # of a two-row table, and many phones on one mobile network share an address.
    class AppVersionsController < BaseController
      def show
        render json: ::AppVersion.check(platform: params[:platform], version: params[:version])
      end
    end
  end
end
