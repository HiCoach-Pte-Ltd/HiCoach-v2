require "test_helper"
require "open3"
require "tmpdir"

# deploy/staging/airwallex-checks.sh, which Joshua runs in Google's Cloud Shell, against a stand-in for gcloud.
class AirwallexChecksScriptTest < ActiveSupport::TestCase
  SCRIPT = Rails.root.join("../deploy/staging/airwallex-checks.sh")
  GCLOUD = <<~'SH'.freeze
    #!/usr/bin/env bash
    echo "$*" >> "$FAKE/calls"
    case "$*" in
      "run services describe"*) echo "the-image:abc" ;;
      "run jobs execute"*) echo "the-run" ;;
      "logging read"*) cat "$FAKE/log" ;;
    esac
  SH

  def run_it(log)
    Dir.mktmpdir do |fake|
      File.write(File.join(fake, "gcloud"), GCLOUD)
      File.chmod(0o755, File.join(fake, "gcloud"))
      File.write(File.join(fake, "log"), log)
      said, status = Open3.capture2e({ "PATH" => "#{fake}:#{ENV['PATH']}", "FAKE" => fake, "PAUSE" => "0" }, "bash", SCRIPT.to_s)
      return [ said, status.success?, File.read(File.join(fake, "calls")) ]
    end
  end

  test "it runs the checks with the test server's code and keys, shows what they said and takes the job away" do
    said, well, calls = run_it("Starting up\n1. A title\n   Should come out: this.\n   Came out: this.\n   right\n\n6. The last\n   right\n\n   For Claude: a row\n\nAll 6 are right. Nothing more to do.\n")
    assert well, said
    assert_includes said, "1. A title\n   Should come out: this.\n   Came out: this.\n   right\n6. The last\n   right\n   For Claude: a row\nAll 6 are right."
    assert_not_includes said, "Starting up"
    assert_match(/run jobs deploy hicoach-staging-airwallex-checks .*--image the-image:abc --command .\/bin\/rails --args airwallex:checks/, calls)
    assert_match(/AIRWALLEX_API_KEY=staging-airwallex-api-key:latest/, calls)
    assert_no_match(/AIRWALLEX_LIVE|hicoach-live/, calls)
    assert_match(/run jobs delete hicoach-staging-airwallex-checks/, calls.lines.last)
  end

  test "no answer is said, and the job still goes" do
    said, well, calls = run_it("It fell over\n")
    assert_not well
    assert_includes said, "Send Claude this line"
    assert_includes said, "It fell over"
    assert_match(/run jobs delete/, calls.lines.last)
  end

  test "it gives the job every setting the sample week's job has, under the same names" do
    names = ->(text) { text.scan(/([A-Z_]+=staging-[a-z-]+:latest)/).flatten.to_set }
    workflow = Rails.root.join("../.github/workflows/staging.yml").read
    sample = names.(workflow[/run jobs deploy "\$SAMPLE_JOB".*/m]).reject { _1.start_with?("SAMPLE_COACH", "GOOGLE_MAPS") }
    assert_empty sample.to_set - names.(SCRIPT.read)
    names.(SCRIPT.read).each { assert_includes workflow, _1 }
  end
end
