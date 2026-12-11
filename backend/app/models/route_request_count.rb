# How many trips Google was asked to measure in a month, for travel in "Earnings" and for distance
# charges together. Google's free requests start again on the 1st, Pacific time.
class RouteRequestCount < ApplicationRecord
  def self.month = Time.current.in_time_zone("America/Los_Angeles").to_date.beginning_of_month
  def self.this_month = find_by(month: month)&.requests.to_i

  def self.add(requests)
    upsert({ month: month, requests: requests }, unique_by: :month,
           on_duplicate: Arel.sql("requests = route_request_counts.requests + EXCLUDED.requests"))
  end
end
