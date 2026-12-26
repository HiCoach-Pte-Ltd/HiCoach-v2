require "test_helper"

# A release changes a table while somebody is still reading it (config/initializers/patient_migrations.rb).
class PatientMigrationsTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  VERSION = 20990101000000

  class AddNote < ActiveRecord::Migration[8.1]
    def change
      create_table(:made_in_the_same_step) { _1.string :name }
      add_column :table_somebody_reads, :note, :string
    end
  end

  setup do
    connection.create_table(:table_somebody_reads) { _1.string :name }
    @reader = connection.pool.checkout
  end

  teardown do
    @reader.rollback_db_transaction if @reading
    connection.pool.checkin(@reader)
    %i[table_somebody_reads made_in_the_same_step].each { connection.drop_table(_1, if_exists: true) }
    pool.schema_migration.delete_version(VERSION.to_s)
  end

  test "a step waits its turn in short tries, and is done once nobody reads the table" do
    start_reading
    waits = []
    stub_const(PatientMigrations, :WAIT, "100ms") do
      release(pause: -> { waits << true; stop_reading if waits.size == 2 })
    end

    assert_equal 2, waits.size
    assert connection.column_exists?(:table_somebody_reads, :note)
    assert connection.table_exists?(:made_in_the_same_step)
    assert_includes pool.schema_migration.versions, VERSION.to_s
  end

  test "a step that never gets its turn stops the release and leaves nothing half done" do
    start_reading
    error = stub_const(PatientMigrations, :WAIT, "50ms") { assert_raises(StandardError) { release(pause: -> { }) } }

    assert_match "lock timeout", error.message
    assert_not connection.column_exists?(:table_somebody_reads, :note)
    assert_not connection.table_exists?(:made_in_the_same_step)
    assert_not_includes pool.schema_migration.versions, VERSION.to_s
  end

  test "the limit ends with the step" do
    before = connection.select_value("SHOW lock_timeout")
    release(pause: -> { })
    assert_equal before, connection.select_value("SHOW lock_timeout")
  end

  private

  def connection = ActiveRecord::Base.connection
  def pool = ActiveRecord::Base.connection_pool

  def start_reading
    @reader.begin_db_transaction
    @reader.select_value("SELECT count(*) FROM table_somebody_reads")
    @reading = true
  end

  def stop_reading
    @reader.rollback_db_transaction
    @reading = false
  end

  # Runs the step as db:prepare does. `pause` is called in place of each wait between two tries.
  def release(pause:)
    migrator = ActiveRecord::Migrator.new(:up, [ AddNote.new("AddNote", VERSION) ], pool.schema_migration, pool.internal_metadata)
    migrator.stub(:sleep, ->(_) { pause.call }) { ActiveRecord::Migration.suppress_messages { migrator.migrate } }
  end
end
