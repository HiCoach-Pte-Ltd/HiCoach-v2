# Whether two times compete: they share at least one whole minute. Times that only touch
# (one ends as the other starts), or share less than a minute, do not.
module Overlap
  MINIMUM_SECONDS = 60

  def self.overlaps?(a_starts_at, a_ends_at, b_starts_at, b_ends_at)
    shared = [ a_ends_at, b_ends_at ].min - [ a_starts_at, b_starts_at ].max
    shared >= MINIMUM_SECONDS
  end
end
