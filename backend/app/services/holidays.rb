module Holidays
  # The most a holiday can last, a coach's or a student's: its last day is no more than 1 year after its first
  # (Joshua, 21 Dec 2026). Every week and day of one is walked, so a last day in the year 9999 stalled the server.
  LONGEST = 1.year

  def self.too_long?(first, last) = last > first + LONGEST
end
