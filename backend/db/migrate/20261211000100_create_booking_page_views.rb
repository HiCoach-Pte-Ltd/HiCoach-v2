# Each time someone opens a coach's booking page (spec, "Coach insights": a profile view; Joshua, 10
# Dec 2026). visitor is a random number kept in their browser: it tells two people apart, never who
# they are.
class CreateBookingPageViews < ActiveRecord::Migration[8.1]
  def change
    create_table :booking_page_views, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true, index: false
      t.uuid :visitor, null: false
      t.datetime :viewed_at, null: false
      t.index %i[coach_profile_id viewed_at]
    end
  end
end
