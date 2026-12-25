# How many trips Google was asked to measure in a month, for travel in "Earnings" and for distance
# charges together. Google's free requests start again on the 1st, Pacific time.
#
# Each login has a share of the month (RouteRequestShare). What it asks for past its share is in beyond_shares too, and
# doesn't count towards the number at which travel stops for everybody. Distance charges are always measured.
class RouteRequestCount < ApplicationRecord
  def self.month = Time.current.in_time_zone("America/Los_Angeles").to_date.beginning_of_month
  def self.this_month = find_by(month: month)&.requests.to_i

  # Counts requests about to be made. by: the login they are for; nil for HiCoach's staff. free_only: the most that
  # travel may bring the month to; past it, or past the login's own share, nothing is counted and Trips::NoneLeft or
  # Trips::ShareUsed is raised.
  def self.add(requests, by: nil, free_only: nil)
    was = nil
    transaction do
      insert({ month: month }, unique_by: :month)
      count = lock.find_by!(month: month) # one at a time, so two can't both take the last ones
      was = count.requests
      beyond = by ? beyond_share(by, requests, stop: free_only) : 0
      raise Trips::NoneLeft if free_only && was - count.beyond_shares + requests > free_only

      count.update!(requests: was + requests, beyond_shares: count.beyond_shares + beyond)
    end
    GoogleFree.tell("distances", was: was, now: was + requests)
  end

  # How many of these are past the login's share.
  def self.beyond_share(user, requests, stop:)
    mine = RouteRequestShare.find_or_initialize_by(user: user, month: month)
    beyond = (mine.requests + requests - RouteRequestShare.of(user)).clamp(0, requests)
    raise Trips::ShareUsed if stop && beyond.positive?

    mine.update!(requests: mine.requests + requests)
    beyond
  end
  private_class_method :beyond_share
end
