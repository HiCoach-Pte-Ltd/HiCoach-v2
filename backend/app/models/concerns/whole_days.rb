# A holiday (CoachHoliday, StudentHoliday): whole Singapore days, from 00:00 on starts_on to 00:00 after ends_on.
module WholeDays
  extend ActiveSupport::Concern

  # Whether it shares any time with starts_at...ends_at. Shortened or moved since, it no longer covers all it cancelled.
  def covers?(starts_at, ends_at)
    Overlap.overlaps?(starts_on.in_time_zone, (ends_on + 1).in_time_zone, starts_at, ends_at)
  end

  # Asked of one that is over: whether removing ended it, not its last day. Only removing leaves a last day before the
  # day it is written on (Holidays::Change, StudentHolidays::Change).
  def removed? = ends_on < updated_at.in_time_zone.to_date
end
