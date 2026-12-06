require "test_helper"

# The answer deadline timer runs every minute; its look-ups of waiting requests use partial indexes.
class LapseIndexesTest < ActiveSupport::TestCase
  def index_on(table, column)
    ActiveRecord::Base.connection.indexes(table).find { _1.columns == [ column ] && _1.where.present? }
  end

  test "waiting reschedule requests are indexed by their new start" do
    index = index_on(:reschedule_requests, "new_starts_at")
    assert index, "no partial index on reschedule_requests(new_starts_at)"
    assert_match "'waiting'", index.where
  end

  test "waiting series requests are indexed by their start date" do
    index = index_on(:recurring_series, "starts_on")
    assert index, "no partial index on recurring_series(starts_on)"
    assert_match "'waiting_for_coach'", index.where
  end
end
