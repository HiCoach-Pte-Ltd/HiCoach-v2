require "test_helper"
require "support/v1_database"

class Import::V1::SourceTest < ActiveSupport::TestCase
  include V1Database::Connected

  test "reads the copy of v1" do
    assert_equal [ { "name" => "admin" }, { "name" => "coach" }, { "name" => "student" } ],
                 Import::V1::Source.rows("SELECT name FROM roles ORDER BY name")
  end

  test "the database refuses a write through it" do
    error = assert_raises(ActiveRecord::StatementInvalid) do
      Import::V1::Source.connection.execute("UPDATE users SET first_name = 'Changed'")
    end
    assert_kind_of PG::ReadOnlySqlTransaction, error.cause
  end
end

class Import::V1::SourceNotOpenedTest < ActiveSupport::TestCase
  test "before it is opened on v1 it reads nothing, and never v2's own database" do
    assert_raises(Import::V1::Source::NotReadOnly) { Import::V1::Source.rows("SELECT email FROM users") }
  end
end
