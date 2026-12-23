# Daily, 3:17 am Singapore time: keeps every active series' lessons created 4 weeks ahead.
class ExtendSeriesJob < ApplicationJob
  queue_as :default

  def perform
    now = Time.current
    # One series that fails is reported and does not stop the others.
    RecurringSeries.where(status: "active").find_each do |series|
      Series::Extend.new(series, now: now, tell_others: true).call
    rescue StandardError => e
      Rails.error.report(e, context: { series_id: series.id })
    end
  end
end
