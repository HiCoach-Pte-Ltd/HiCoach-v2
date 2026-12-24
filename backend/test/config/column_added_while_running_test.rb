require "test_helper"

class ColumnAddedWhileRunningTest < ActiveSupport::TestCase
  class Thing < ApplicationRecord
    self.table_name = "things_for_this_test"
  end

  # A release changes the database while the servers before it still take bookings, each in a transaction. PostgreSQL
  # refuses a question it remembers once "all columns" would mean other ones.
  test "a server goes on when a release adds a column" do
    connection = Thing.connection
    connection.create_table(:things_for_this_test, id: :uuid) { _1.string :name }
    thing = Thing.create!(name: "A lesson")
    2.times { Thing.find(thing.id) }

    connection.execute("ALTER TABLE things_for_this_test ADD COLUMN added integer")

    assert_equal "A lesson", Thing.find(thing.id).name
    assert_equal "A lesson", Thing.where(name: "A lesson").lock.sole.name
  end
end
