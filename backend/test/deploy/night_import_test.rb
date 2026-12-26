require "test_helper"
require "open3"
require "tmpdir"

# deploy/rehearsal/setup.sh, "live import": what Joshua pastes on the night of the move, against a stand-in for gcloud.
class NightImportTest < ActiveSupport::TestCase
  ROOT = Rails.root.join("..")
  PASTES = %w[docs/deploy/live.md docs/deploy/cutover.md].flat_map { ROOT.join(_1).read.scan(/bash rehearsal\.sh (live import [a-z][^`\n|]*)/) }
                                                         .flatten.map(&:strip).uniq.freeze
  GCLOUD = <<~'SH'.freeze
    #!/usr/bin/env bash
    echo "$*" >> "$FAKE/calls"
    if [ -n "${QUIETLY:-}" ] && [[ "$*" == "$QUIETLY"* ]]; then exit 1; fi
    case "$*" in
      "projects describe"*) echo 222 ;;
      "sql instances describe"*state*) echo RUNNABLE ;;
      "sql instances describe"*activationPolicy*) echo ALWAYS ;;
      "run worker-pools list"*) echo "${WORKERS:-[]}" ;;
      "run services describe"*) echo "the-image:abc" ;;
      "run jobs executions list"*runningCount*) printf 'earlier-run\t\n%b' "${RUNNING:-}" ;;
      "run jobs executions list"*) echo "the-run" ;;
      "logging read"*) echo "What the job said"; echo 'open "daniel.reyes@oldapp.example 1234.pdf": denied'; echo 'GET https://storage.example/v1/daniel.reyes%40oldapp.example%201234.pdf 403' ;;
      "storage ls"*) if [ -n "${LISTED:-}" ]; then echo "$LISTED" >&2; exit 1; fi ;;
    esac
  SH

  TYPED = { "empty" => "EMPTY LIVE", "statements-write" => "WRITE STATEMENTS" }.freeze

  def run_it(line, typed: TYPED.fetch(line.split[2], "WRITE LIVE"), **env)
    Dir.mktmpdir do |fake|
      { "gcloud" => GCLOUD, "sleep" => "#!/bin/sh\n" }.each { |name, text| File.write(File.join(fake, name), text, perm: 0o755) }
      said, status = Open3.capture2e({ "PATH" => "#{fake}:#{ENV['PATH']}", "FAKE" => fake }.merge(env.transform_keys(&:to_s)),
                                     "bash", ROOT.join("deploy/rehearsal/setup.sh").to_s, *line.split, stdin_data: "#{typed}\n")
      return [ said, status.success?, File.read(File.join(fake, "calls")) ]
    end
  end

  test "each import line on the page of the night runs its step" do
    assert_operator PASTES.size, :>=, 12, PASTES.inspect
    PASTES.each do |line|
      said, well, calls = run_it(line)
      assert well, "#{line}\n#{said}"
      assert_includes said, "What the job said", line
      assert_no_match(/daniel|oldapp/, said, "Joshua sends Claude what it prints")
      assert_match(/run jobs execute hicoach-live-/, calls, line)
      assert_equal line.match?(/write|fill\z/), calls.include?("WRITE=1"), line
    end
  end

  test "the coaches' statements go into an empty private folder that Google clears, by a job of its own, with the jobs on too" do
    on = '[{"metadata": {"name": "hicoach-live-jobs"}}]'
    bucket = "gs://hicoach-live-v1-statements"
    said, well, calls = run_it("live import statements-write", WORKERS: on)
    assert well, said
    assert_operator calls.index("storage rm #{bucket}/**"), :<, calls.index("run jobs execute hicoach-live-statements")
    assert_includes calls, "buckets update #{bucket} --lifecycle-file="
    assert_match(/jobs deploy hicoach-live-statements .*bucket=hicoach-live-v1-statements,mount-options=uid=1000;gid=1000 .*V1_STATEMENTS_DIR=\/v1-statements/, calls)
    assert_includes said, "storage/browser/hicoach-live-v1-statements"

    # Made the first time, for nobody but the project's own people.
    _, _, calls = run_it("live import statements-write", QUIETLY: "storage buckets describe")
    assert_match(/buckets create #{bucket} .*--public-access-prevention/, calls)

    # The counts write nothing and get no folder. PDFs that can't be cleared stop it before new ones are made.
    said, well, calls = run_it("live import statements-dry", WORKERS: on)
    assert well, said
    assert_no_match(/v1-statements|STATEMENTS_DIR/, calls)
    said, well, calls = run_it("live import statements-write", QUIETLY: "storage rm")
    assert_not well
    assert_match(/no new ones were made/, said)
    assert_no_match(/run jobs execute/, calls)
  end

  test "the statements' folder counts as empty only when Google says so" do
    said, well, calls = run_it("live import statements-write", LISTED: "ERROR: (gcloud.storage.ls) One or more URLs matched no objects.")
    assert well, said
    assert_no_match(/storage rm/, calls)

    said, well, calls = run_it("live import statements-write", LISTED: "ERROR: (gcloud.storage.ls) There was a problem refreshing your sign-in.")
    assert_not well
    assert_match(/STOPPED: Couldn't see whether PDFs/, said)
    assert_no_match(/run jobs (deploy|execute)/, calls)
  end

  test "all that empty named and Joshua dealt with is passed on, in any order" do
    _, _, calls = run_it("live import empty people=1 settled=int_a,int_b rows=42")
    assert_includes calls, "MONEY_ROWS=42|PEOPLE=1|SETTLED=int_a,int_b"
    assert_operator calls.index("sql backups create"), :<, calls.index("run jobs execute")
    _, _, calls = run_it("live import empty")
    assert_match(/MONEY_ROWS=0\|PEOPLE=0\|SETTLED=\|/, calls)
  end

  test "only emptying reaches the pictures of IDs, to delete them and not to open them" do
    ids = /buckets add-iam-policy-binding gs:\/\/hicoach-live-ids --member=serviceAccount:hicoach-live-import@\S+ --role=(\S+)/
    _, _, calls = run_it("live import empty")
    assert_equal [ [ "roles/storage.legacyBucketWriter" ] ], calls.scan(ids)
    assert_match(/jobs deploy .*\|ID_BUCKET=hicoach-live-ids\|MEDIA_SIGNER=hicoach-live-run@/, calls)
    assert_includes ROOT.join("deploy/live/setup.sh").read, "\nID_BUCKET=hicoach-live-ids\n"

    (PASTES.reject { _1.include?(" empty") }).each { |line| assert_not_includes run_it(line).last, "hicoach-live-ids", line }

    # A live server from before the pictures has no such bucket, and is emptied as before.
    _, well, calls = run_it("live import empty", QUIETLY: "storage buckets describe")
    assert well
    assert_match(/SETTLED= /, calls)
  end

  test "a step waits while another is still running at Google, before anything is asked, made or changed" do
    said, well, calls = run_it("live import empty", RUNNING: 'the-other\t1\n')
    assert_not well
    assert_match(/STOPPED: A step is still running at Google \(the-other\)/, said)
    assert_no_match(/jobs deploy|jobs execute|backups create/, calls)
  end

  test "a command of Google's that fails without a word doesn't leave a screen that just ends" do
    said, well, = run_it("live import dry", QUIETLY: "projects describe hicoach-live --format")
    assert_not well
    assert_match(/STOPPED: this ended before it was done. Run the same command again/, said)
    # A check that failed has said so itself.
    said, well, = run_it("live import check", QUIETLY: "run jobs execute")
    assert_not well
    assert_match(/The step ended with an error/, said)
    assert_no_match(/STOPPED/, said)
  end

  test "nothing runs for a word it doesn't know, without the words typed, or with the jobs on" do
    [ run_it("live import empty rows=42 pepole=1"), run_it("live import write now"), run_it("live import write", typed: "yes"), run_it("live import"),
      run_it("live import dry", WORKERS: '[{"metadata": {"name": "hicoach-live-jobs"}}]') ].each do |said, well, calls|
      assert_not well, said
      assert_match(/STOPPED: /, said)
      assert_no_match(/run jobs (deploy|execute)|backups create/, calls)
    end
  end
end
