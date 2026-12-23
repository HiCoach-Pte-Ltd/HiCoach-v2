require "test_helper"

# A database that keeps its connections and never answers. Here it is a pass-through to the real one that can be stopped.
class FrozenDatabaseTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  class Frozen < ActiveRecord::Base
    self.abstract_class = true
  end

  class Gate
    attr_reader :port

    # A block that opens a line to the real database.
    def initialize(&line)
      @open = true
      @server = TCPServer.new("127.0.0.1", 0)
      @port = @server.addr[1]
      @accepting = Thread.new { loop { join(@server.accept, line.call) } }
    end

    def freeze! = @open = false
    def thaw! = @open = true
    def close = [ @accepting.kill, @server.close ]

    private

    def join(here, there) = [ [ here, there ], [ there, here ] ].each { |from, to| Thread.new { pass(from, to) } }

    # What was sent into the freeze arrives after it, the hang-up last, as at a real server.
    def pass(from, to)
      while (bytes = from.readpartial(65_536))
        sleep 0.01 until @open
        to.write(bytes)
      end
    rescue IOError, SystemCallError
      sleep 0.01 until @open
      to.close
    end
  end

  setup do
    config = ActiveRecord::Base.connection_db_config.configuration_hash
    here = ActiveRecord::Base.connection.raw_connection
    @gate = Gate.new { here.host.start_with?("/") ? UNIXSocket.new("#{here.host}/.s.PGSQL.#{here.port}") : TCPSocket.new(here.host, here.port) }
    Frozen.establish_connection(config.merge(host: "127.0.0.1", port: @gate.port, connect_timeout: 2, answer_timeout: 0.3, retry_deadline: 0.1))
    ask("SELECT 1")
  end

  teardown do
    @gate.thaw!
    Frozen.remove_connection
    @gate.close
  end

  def ask(sql) = Frozen.connection.select_value(sql)
  # With a value of its own, so that Rails prepares it first.
  def ask_prepared(number) = Frozen.connection.exec_query("SELECT $1::int + #{number}", "Test", [ 1 ], prepare: true)

  def gives_up(within: 5, &)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    Timeout.timeout(20) { assert_raises(ActiveRecord::ConnectionFailed, &) }
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, within
  end

  test "a question is given up, and the next one is answered once the database is back" do
    @gate.freeze!
    gives_up { ask("SELECT 1") }
    @gate.thaw!
    assert_equal 2, ask("SELECT 2")
  end

  test "a transaction is given up without waiting for its ROLLBACK" do
    gives_up do
      Frozen.transaction do
        ask("SELECT 1")
        @gate.freeze!
        ask("SELECT 1")
      end
    end
    @gate.thaw!
    assert_equal 2, ask("SELECT 2")
  end

  test "so is one that froze while a question was being prepared" do
    gives_up do
      Frozen.transaction do
        ask("SELECT 1")
        @gate.freeze!
        ask_prepared(rand(1_000_000))
      end
    end
    @gate.thaw!
    assert_equal 2, ask("SELECT 2")
  end

  # Or half of a charge would be saved without the other half.
  test "a transaction that was cut off can't carry on, even when the error was caught" do
    Timeout.timeout(20) do
      assert_raises(ActiveRecord::ConnectionFailed, ActiveRecord::ConnectionNotEstablished) do
        Frozen.transaction do
          Frozen.connection.execute("SELECT 1")
          @gate.freeze!
          begin
            Frozen.connection.execute("SELECT 1")
          rescue ActiveRecord::ConnectionFailed
            @gate.thaw!
          end
          Frozen.connection.execute("SELECT 2")
        end
      end
    end
  end

  test "only a web server that runs no jobs has the limits" do
    limits = ->(env) do
      saved = ENV.to_h
      ENV.update({ "WEB_SERVER" => nil, "SOLID_QUEUE_IN_PUMA" => nil }.merge(env))
      ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/database.yml"))["production"].values.map { _1.values_at("connect_timeout", "answer_timeout", "variables") }.uniq
    ensure
      ENV.replace(saved)
    end
    assert_equal [ [ 5, 35, { "statement_timeout" => "30s" } ] ], limits.("WEB_SERVER" => "1")
    [ {}, { "JOBS_WORKER" => "1" }, { "WEB_SERVER" => "1", "SOLID_QUEUE_IN_PUMA" => "1" } ].each { assert_equal [ [ nil, nil, nil ] ], limits.(_1), _1.to_s }
    assert_match(/^ENV\["WEB_SERVER"\] = "1".*^require_relative "config\/environment"/m, Rails.root.join("config.ru").read)
  end
end
