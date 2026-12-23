require "test_helper"

# A problem the code caught is written to the log, so that someone can find it (config/initializers/error_log.rb).
class ErrorLogTest < ActiveSupport::TestCase
  test "a caught problem that is reported is written to the log with what it was about" do
    lines = logged { Rails.error.report(ArgumentError.new("the bucket said no"), handled: true, context: { file: "photos/1.jpg" }) }

    line = lines.lines.grep(/Error report:/).sole
    assert_includes line, "ArgumentError: the bucket said no"
    assert_includes line, '"file":"photos/1.jpg"'
  end

  test "what Rails adds to a report, such as the controller, is written by its class, and a list as words" do
    loop_back = []
    loop_back << loop_back
    line = logged { Rails.error.report(ArgumentError.new("x"), handled: true, context: { controller: Object.new, left: [ :a, 2 ], again: loop_back }) }

    assert_includes line, '"controller":"Object"'
    assert_includes line, '"left":["a","2"]'
  end

  class BreaksJob < ApplicationJob
    def perform = raise(ArgumentError, "boom")
  end

  test "a job that fails and nobody caught is written too" do
    lines = logged { assert_raises(ArgumentError) { ActiveJob::Base.execute(BreaksJob.new.serialize) } }
    assert_includes lines.lines.grep(/Error report:/).sole, "ArgumentError: boom"
  end

  test "a warning is written as a warning" do
    assert_match(/WARN.*Error report: ArgumentError: slow/, logged(formatted: true) {
      Rails.error.report(ArgumentError.new("slow"), handled: true, severity: :warning)
    })
  end

  private

  def logged(formatted: false)
    out = StringIO.new
    logger = ActiveSupport::Logger.new(out)
    logger.formatter = ->(severity, _time, _program, message) { "#{severity} #{message}\n" } if formatted
    was = Rails.logger
    Rails.logger = logger
    yield
    out.string
  ensure
    Rails.logger = was
  end
end
