require "test_helper"
require "open3"
require "tmpdir"

# "bash live.sh lost-hours" against the stand-in for Google Cloud: it shows the whole list, or says that it isn't whole.
# What is in the list: test/services/payments/lost_hours_test.rb.
class LostHoursCommandTest < ActiveSupport::TestCase
  WHOLE = "Made at Airwallex since 24 Dec 2026 14:05, Singapore time, and not in HiCoach:\n\nGIVE BACK S$80.00: it was taken.\nNOT YET: 1 to put right. 1 named.\n"

  setup do
    @fake = Dir.mktmpdir
    FileUtils.mkdir_p(File.join(@fake, "things"))
    File.write(File.join(@fake, "things/projects--hicoach-live"), "")
    File.write(File.join(@fake, "web.json"), "{}")
  end
  teardown { FileUtils.rm_rf(@fake) }

  def run_it(at, list, **env)
    File.write(File.join(@fake, "task-said"), list)
    said, status = Open3.capture2e({ "PATH" => "#{Rails.root.join('test/support/fake_cloud')}:#{ENV['PATH']}", "FAKE" => @fake, "PAUSE" => "0", "HOME" => @fake }.merge(env.transform_keys(&:to_s)),
                                   "bash", Rails.root.join("../deploy/live/setup.sh").to_s, "lost-hours", stdin_data: "#{at}\n", chdir: @fake)
    [ said, status.success? ]
  end

  test "it asks for the time and shows the whole list" do
    said, well = run_it("2026-12-24 14:05", WHOLE)
    assert well, said
    assert_match(/GIVE BACK S\$80.00: it was taken.\nNOT YET: 1 to put right/, said)
    assert_match(/jobs execute hicoach-live-task .*--args=airwallex:lost_hours --update-env-vars=BACK_TO=2026-12-24 14:05/, File.read(File.join(@fake, "calls")).delete("\\"))
  end

  test "no list, half a list or a task that failed never reads as nothing to do" do
    [ [ "", {} ], [ WHOLE.lines[0..2].join, {} ], [ WHOLE.sub(/^GIVE BACK.*\n/, ""), {} ], [ WHOLE, { FAIL_ALL: "jobs execute" } ], [ WHOLE, { FAIL_ALL: "logging read" } ], [ WHOLE, { FAIL_ALL: "executions list" } ] ].each do |list, env|
      said, well = run_it("2026-12-24 14:05", list, **env)
      assert_not well, said
      assert_match(/does NOT mean that nothing is left/, said)
    end
  end

  test "a time that doesn't exist, or none, reads nothing" do
    [ "", "yesterday", "2026-12-24 14:65", "2026-11-31 10:00", "24 Dec 14:05" ].each do |at|
      said, well = run_it(at, WHOLE)
      assert_not well
      assert_match(/That isn't a time like/, said)
    end
    assert_no_match(/execute/, File.read(File.join(@fake, "calls")))
  end
end
