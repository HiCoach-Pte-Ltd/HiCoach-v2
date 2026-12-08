# Daily, 3:23 am Singapore time: keeps every weekly group class's weeks made 4 weeks ahead.
class ExtendWeeklyClassesJob < ApplicationJob
  queue_as :default

  def perform
    now = Time.current
    # One class that fails is reported and does not stop the others.
    GroupClassSeries.where(status: "active").find_each do |series|
      GroupClasses::ExtendWeekly.new(series, now: now).call
    rescue StandardError => e
      Rails.error.report(e, context: { group_class_series_id: series.id })
    end
  end
end
