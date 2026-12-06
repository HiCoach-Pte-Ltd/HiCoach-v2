# What the coach journeys need on the existing tables:
#   - how much of each lesson (and each lesson a series will create) is paid with reserved credit;
#     the rest of the price is the card part (credits are minutes: 60 = 1 credit);
#   - a series' own snapshots of the rate, cancellation window, court booker and title, and the last
#     date whose lessons have been created;
#   - who answered a reschedule request and when, and the last date of an "until" request;
#   - how many minutes of credit a waiver gave back.
class AddCoachJourneyColumns < ActiveRecord::Migration[8.1]
  def up
    add_column :lessons, :reserved_credit_minutes, :integer, null: false, default: 0

    add_column :recurring_series, :rate_cents, :integer                     # SGD cents, filled below, then required
    add_column :recurring_series, :cancellation_window_hours, :integer, null: false, default: 24
    add_column :recurring_series, :court_booker, :string                   # student | coach
    add_column :recurring_series, :title, :string
    add_column :recurring_series, :reserved_credit_minutes, :integer, null: false, default: 0
    add_column :recurring_series, :lessons_created_until, :date            # Singapore date

    # A series made before this column existed takes the coach's rate for its sport (a series with no
    # such rate stops the migration rather than getting a made-up one).
    execute <<~SQL
      UPDATE recurring_series SET rate_cents = coach_sports.hourly_rate_cents
      FROM coach_sports
      WHERE coach_sports.coach_profile_id = recurring_series.coach_profile_id
        AND coach_sports.sport_id = recurring_series.sport_id
    SQL
    change_column_null :recurring_series, :rate_cents, false

    add_column :reschedule_requests, :answered_at, :datetime
    add_reference :reschedule_requests, :answered_by, type: :uuid, null: true, foreign_key: { to_table: :users }
    add_column :reschedule_requests, :until_on, :date                      # last date of an "until" request, Singapore

    add_column :cancellations, :waived_minutes, :integer
  end

  def down
    remove_column :cancellations, :waived_minutes
    remove_column :reschedule_requests, :until_on
    remove_reference :reschedule_requests, :answered_by, foreign_key: { to_table: :users }
    remove_column :reschedule_requests, :answered_at
    %i[lessons_created_until reserved_credit_minutes title court_booker cancellation_window_hours rate_cents].each do
      remove_column :recurring_series, _1
    end
    remove_column :lessons, :reserved_credit_minutes
  end
end
