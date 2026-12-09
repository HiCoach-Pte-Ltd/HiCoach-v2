module Admin
  # How long people take to answer bookings, lesson links, move requests and cancellations, over
  # the last 30 days, for all coaches and for each (Admin::ResponseTimes). Read only.
  class ResponseTimesController < BaseController
    # GET /response_times
    def index
      times = ResponseTimes.new(now: Time.current)
      @overall = times.overall
      @by_coach = times.by_coach
    end
  end
end
