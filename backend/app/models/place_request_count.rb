# How many place suggestions and place look-ups Google was asked for in its month, of everybody together. It stops
# nothing: staff are told once when either passes Google's free number (GoogleFree).
class PlaceRequestCount < ApplicationRecord
  def self.add(kind)
    now = upsert({ month: RouteRequestCount.month, kind: kind, requests: 1 }, unique_by: %i[month kind], returning: :requests,
                 on_duplicate: Arel.sql("requests = place_request_counts.requests + 1")).first["requests"]
    GoogleFree.tell(kind, was: now - 1, now: now)
  end
end
