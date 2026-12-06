# Daily, 3:17 am Singapore time: keeps every active series' lessons created 4 weeks ahead.
class ExtendSeriesJob < ApplicationJob
  queue_as :default

  def perform
    now = Time.current
    RecurringSeries.where(status: "active").find_each { Series::Extend.new(_1, now: now).call }
  end
end
