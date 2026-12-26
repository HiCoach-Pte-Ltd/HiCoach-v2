require "test_helper"
require "open3"
require "tmpdir"

# deploy/staging/staff.sh, which Joshua runs in Google's Cloud Shell, against a stand-in for gcloud.
class StaffScriptTest < ActiveSupport::TestCase
  SCRIPT = Rails.root.join("../deploy/staging/staff.sh")
  GCLOUD = <<~'SH'.freeze
    #!/usr/bin/env bash
    echo "$*" >> "$FAKE/calls"
    case "$*" in
      "run jobs execute"*admin:staff*) echo list-run ;;
      "run jobs execute"*) echo add-run ;;
      "logging read"*list-run*) [ -z "${SILENT:-}" ] || exit 0; echo "Starting up"; echo "On the staff list now: lee@hicoach.app" ;;
      "logging read"*add-run*) echo "sam@hicoach.app is on the staff list and can approve payouts." ;;
    esac
  SH

  def run_it(typed, **env)
    Dir.mktmpdir do |fake|
      File.write(File.join(fake, "gcloud"), GCLOUD)
      File.chmod(0o755, File.join(fake, "gcloud"))
      said, status = Open3.capture2e({ "PATH" => "#{fake}:#{ENV['PATH']}", "FAKE" => fake, "PAUSE" => "0" }.merge(env.transform_keys(&:to_s)), "bash", SCRIPT.to_s, stdin_data: typed)
      return [ said, status.success?, File.read(File.join(fake, "calls")) ]
    end
  end

  test "it shows the list first, then adds the typed address on the test site" do
    said, well, calls = run_it("sam@hicoach.app\nyes\n")
    assert well, said
    assert_match(/On the staff list now: lee@hicoach.app.*sam@hicoach.app is on the staff list/m, said)
    added = calls.lines.grep(/payout_approver/)
    assert_equal 1, added.size
    assert_match(/execute hicoach-staging-sample-week --project hicoach-app .*--args=admin:payout_approver --update-env-vars=EMAIL=sam@hicoach.app /, added.first)
    assert_no_match(/hicoach-live/, calls)
  end

  test "without one @hicoach.app address and a yes, or when the list can't be read, nobody is added" do
    [ "", "\n", "sam@hicoach.app\n", "sam@hicoach.app\nno\n", "sam@gmail.com\nyes\n", "sam@hicoach.app,X=1\nyes\n", "sam@hicoach.app lee@hicoach.app\nyes\n" ].each do |typed|
      said, _, calls = run_it(typed)
      assert_match(/Nothing was changed/, said)
      assert_no_match(/payout_approver/, calls)
    end
    said, well, calls = run_it("sam@hicoach.app\nyes\n", SILENT: "1")
    assert_not well
    assert_match(/couldn't be read. Nothing was changed/, said)
    assert_no_match(/payout_approver/, calls)
  end
end
