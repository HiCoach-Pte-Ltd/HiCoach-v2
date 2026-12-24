module Admin
  # What the last runs of the money jobs couldn't do, and the records that have failed for hours (Admin::TimedWork). Read only.
  class TimedWorkController < BaseController
    # GET /timed_work
    def index = @work = TimedWork.new(now: Time.current)
  end
end
