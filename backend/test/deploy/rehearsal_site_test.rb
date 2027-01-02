require "test_helper"
require "open3"
require "pty"
require "tmpdir"

# deploy/rehearsal/setup.sh, "site" and "open": the sign-in of the site with the old app's data copy, which Joshua runs in
# Google's Cloud Shell, against a stand-in for gcloud.
class RehearsalSiteTest < ActiveSupport::TestCase
  SCRIPT = Rails.root.join("../deploy/rehearsal/setup.sh")
  GCLOUD = <<~'SH'.freeze
    #!/usr/bin/env bash
    echo "$*" >> "$FAKE/calls"
    case "$*" in
      "projects describe"*) echo 222 ;;
      "sql instances describe"*state*) echo RUNNABLE ;;
      "sql instances describe"*activationPolicy*) echo ALWAYS ;;
      "sql instances describe"*) echo '{"ipAddresses": [{"type": "PRIVATE", "ipAddress": "10.0.0.3"}]}' ;;
      "run services describe"*) echo "the-image:abc" ;;
      "config get-value account"*) echo owner@example.sg ;;
      "secrets describe rehearsal-sign-in-code"*) [ -e "$FAKE/code" ] || [ -n "${HAS_CODE:-}" ] || exit 1 ;;
      "secrets create rehearsal-sign-in-code"*) cat > "$FAKE/code" ;;
      "secrets versions access"*rehearsal-sign-in-code*) echo 0123456789abcdef ;;
    esac
  SH

  def run_it(command, **env)
    Dir.mktmpdir do |fake|
      File.write(File.join(fake, "gcloud"), GCLOUD, perm: 0o755)
      said, status = Open3.capture2e({ "PATH" => "#{fake}:#{ENV['PATH']}", "FAKE" => fake }.merge(env.transform_keys(&:to_s)), "bash", SCRIPT.to_s, command)
      code = File.join(fake, "code")
      return [ said, status.success?, File.read(File.join(fake, "calls")), (File.read(code) if File.exist?(code)) ]
    end
  end

  test "site makes the code once, for the site's own account alone, and never shows it" do
    said, well, calls, code = run_it("site")
    assert well, said
    assert_match(/\A[0-9a-f]{16}\z/, code)
    assert_operator code.size, :>=, RehearsalSite::SHORTEST
    assert_no_match(/#{code}/, said + calls)
    assert_equal [ "--member=serviceAccount:hicoach-rehearsal-run@hicoach-app.iam.gserviceaccount.com" ],
                 calls.lines.grep(/secrets add-iam-policy-binding rehearsal-sign-in-code/).map { _1[/--member=\S+/] }
    deployed = calls.lines.grep(/run deploy/).sole
    assert_includes deployed, "REHEARSAL_SIGN_IN_CODE=rehearsal-sign-in-code:latest"
    assert_includes deployed, "WEB_BASE_URL=https://rehearsal.invalid"
    assert_includes deployed, "--no-allow-unauthenticated"
    assert_no_match(/allUsers|allAuthenticatedUsers/, calls)
    assert_equal [ "--member=user:owner@example.sg" ], calls.lines.grep(/run\.invoker/).map { _1[/--member=\S+/] }

    _, well, calls, = run_it("site", HAS_CODE: "1")
    assert well
    assert_no_match(/secrets create/, calls)
  end

  test "open shows the code and opens the way, and says what to run when there is none yet" do
    said, well, calls, = run_it("open", HAS_CODE: "1")
    assert well, said
    assert_includes said, "0123456789abcdef"
    assert_match(/run services proxy hicoach-backend-rehearsal .*--port 8080/, calls)

    said, well, calls, = run_it("open")
    assert_not well
    assert_match(/Run: bash rehearsal.sh site/, said)
    assert_no_match(/services proxy/, calls)
  end

  test "on a real screen the code goes once it is copied, before the way opens" do
    Dir.mktmpdir do |fake|
      File.write(File.join(fake, "gcloud"), GCLOUD, perm: 0o755)
      screen = +""
      PTY.spawn({ "PATH" => "#{fake}:#{ENV['PATH']}", "FAKE" => fake, "HAS_CODE" => "1" }, "bash", SCRIPT.to_s, "open") do |out, typed, pid|
        Timeout.timeout(20) do
          screen << out.readpartial(4096) until screen.include?("copied it. ")
          assert_no_match(/services proxy/, File.read(File.join(fake, "calls")))
          typed.puts
          loop { screen << out.readpartial(4096) }
        end
      rescue EOFError, Errno::EIO # the script ended
        Process.wait(pid)
      end
      assert_match(/0123456789abcdef\r\nPress Enter once you have copied it. \r\n\e\[2A\e\[J/, screen)
      assert_match(/services proxy/, File.read(File.join(fake, "calls")))
    end
  end
end
