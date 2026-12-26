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
    uses("hicoach-live-2")
  end
  teardown { FileUtils.rm_rf(@fake) }

  # broken: the newest version of the web server, which didn't start, so visitors still get web-1.
  def uses(database, web: database, broken: web)
    { "task.json" => database, "web-1.json" => web, "web-2.json" => broken }.each do |file, name|
      annotations = name ? { "run.googleapis.com/cloudsql-instances" => "hicoach-live:asia-southeast1:#{name}" } : {}
      File.write(File.join(@fake, file), JSON.pretty_generate(spec: { template: { metadata: { annotations: annotations } } }))
    end
    newest = JSON.parse(File.read(File.join(@fake, "web-2.json")))
    File.write(File.join(@fake, "web.json"), JSON.pretty_generate(newest.merge(status: { traffic: [ { revisionName: "web-1", percent: 100 }, { revisionName: "web-2", tag: "new" } ] })))
  end

  def run_it(at, list, command: "lost-hours", **env)
    File.write(File.join(@fake, "task-said"), list)
    said, status = Open3.capture2e({ "PATH" => "#{Rails.root.join('test/support/fake_cloud')}:#{ENV['PATH']}", "FAKE" => @fake, "PAUSE" => "0", "HOME" => @fake }.merge(env.transform_keys(&:to_s)),
                                   "bash", Rails.root.join("../deploy/live/setup.sh").to_s, command, stdin_data: "#{at}\n", chdir: @fake)
    [ said, status.success? ]
  end

  test "it asks for the time and shows the whole list" do
    said, well = run_it("2026-12-24 14:05", WHOLE)
    assert well, said
    assert_match(/GIVE BACK S\$80.00: it was taken.\nNOT YET: 1 to put right/, said)
    assert_match(/jobs execute hicoach-live-task .*--args=airwallex:lost_hours --update-env-vars=BACK_TO=2026-12-24 14:05/, File.read(File.join(@fake, "calls")).delete("\\"))
  end

  test "a refund to make known counts as a line, so a list without it isn't whole" do
    list = "MAKE KNOWN: S$155.04 went back to the student.\nThe payments are right. Make the refund known in HiCoach before the jobs are on. 1 named.\n"
    said, well = run_it("2026-12-24 14:05", list)
    assert well, said
    said, well = run_it("2026-12-24 14:05", list.lines.last)
    assert_not well, said
  end

  test "it asks nothing while HiCoach still uses the damaged database, which would say that nothing is left" do
    nothing = "Nothing is left to put right at Airwallex. 0 named.\n"
    [ [ "hicoach-live", {} ], [ "hicoach-live-2", { web: "hicoach-live" } ] ].each do |database, web|
      uses(database, **web)
      said, well = run_it("2026-12-24 14:05", nothing)
      assert_not well, said
      assert_match(/still uses the damaged database.*Do step 5 first/, said)
      assert_no_match(/Nothing is left/, said)
    end
    uses(nil)
    said, well = run_it("2026-12-24 14:05", nothing)
    assert_not well
    assert_match(/Couldn't see which database/, said)
    assert_no_match(/execute/, File.read(File.join(@fake, "calls")))
  end

  test "restore-done keeps the copy while HiCoach uses it, or when that can't be seen" do
    copy = File.join(@fake, "things/sql_instances--hicoach-restore-test")
    [ "run_jobs--hicoach-live-task", "run_services--hicoach-live-web" ].each { File.write(File.join(@fake, "things", _1), "") }
    File.write(copy, "")
    [ [ "hicoach-restore-test", {} ], [ "hicoach-live", { web: "hicoach-restore-test" } ], [ "hicoach-live", { web: "hicoach-restore-test", broken: "hicoach-live" } ], [ nil, {} ], [ "hicoach-live", { web: nil } ] ].each do |database, web|
      uses(database, **web)
      said, well = run_it("", "", command: "restore-done")
      assert_not well, said
      assert_match(/Nothing was deleted/, said)
      assert_path_exists copy
    end

    uses("hicoach-live")
    said, well = run_it("", "", command: "restore-done")
    assert well, said
    assert_not File.exist?(copy)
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
