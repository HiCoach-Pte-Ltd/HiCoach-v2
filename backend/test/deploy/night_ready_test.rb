require "test_helper"
require "open3"
require "tmpdir"

# "bash live.sh ready" the evening before the old app closes: READY, or what is missing. Each thing it looks at is taken
# away once, against the stand-in for Google Cloud (test/support/fake_cloud).
class NightReadyTest < ActiveSupport::TestCase
  ROOT = Rails.root.join("..")
  DOOR = "203.0.113.9"
  DOOR6 = "2001:db8:0:9::"
  VERSION = "0123456789abcdef0123456789abcdef01234567"
  KEYS = %w[CLIENTID12345 APIKEY1234567890123456789 whsec_1234567890abcdef AKIA1234567890123456 SmtpPass1234567890123456/+=].freeze
  NIGHT_KEYS = %w[live-copy-private-key live-copy-public-key live-v1-reader-password live-v1-database-url].freeze

  setup do
    @fake = Dir.mktmpdir
    @home = Dir.mktmpdir
    FileUtils.cp(ROOT.join("deploy/live/setup.sh"), File.join(@home, "live.sh"))
    everything_ready!
  end
  teardown { [ @fake, @home ].each { FileUtils.rm_rf(_1) } }

  def run_it(*words, typed: "", **env)
    path = "#{Rails.root.join('test/support/fake_cloud')}:#{ENV['PATH']}"
    said, status = Open3.capture2e({ "PATH" => path, "FAKE" => @fake, "PAUSE" => "0", "HOME" => @home }.merge(env.transform_keys(&:to_s)),
                                   "bash", "live.sh", *words, stdin_data: "#{typed}\n", chdir: @home)
    [ said, status.success? ]
  end

  def write(name, text) = File.join(@fake, name).then { FileUtils.mkdir_p(File.dirname(_1)) && File.write(_1, text) }
  def remove(name) = File.delete(File.join(@fake, name))

  # The live server on the evening before: made, released, watched, and the night's own things done. Made once, then copied.
  def everything_ready!
    @@ready ||= begin
      said, well = run_it("make", typed: ([ "yes" ] + KEYS).join("\n"))
      assert well, said
      records = %w[hicoach.app www.hicoach.app api.hicoach.app admin.hicoach.app].map { "_acme-challenge.#{_1} CNAME #{_1}.authorize.certificatemanager.goog." }
      write("dns", (records + %w[hicoach.app www.hicoach.app api.hicoach.app admin.hicoach.app].flat_map { [ "#{_1} A #{DOOR}", "#{_1} AAAA #{DOOR6}" ] }).join("\n") + "\n")
      settings = { AIRWALLEX_LIVE: "1", WEB_BASE_URL: "https://hicoach.app", ADMIN_HOST: "admin.hicoach.app", LOAD_BALANCER_IPS: "#{DOOR},#{DOOR6}/64" }
      write("web.json", { metadata: { annotations: { "run.googleapis.com/ingress": "internal-and-cloud-load-balancing" } },
                          spec: { template: { spec: { containers: [ { env: settings.map { |name, value| { name:, value: } } } ] } } },
                          status: { traffic: [ { revisionName: "web-1", percent: 0 }, { revisionName: "web-2", percent: 100 } ] } }.to_json)
      write("web-2.json", { metadata: { annotations: { "client.knative.dev/user-image": "asia/hicoach/backend:#{VERSION}" } },
                            spec: { containers: [ { image: "asia/hicoach/backend@sha256:abc" } ] } }.to_json)
      write("test-site.json", { env: [ { name: "COACH_APP_URL", value: "https://hicoach-test.web.app" } ] }.to_json)
      write("values/live-blocked-words", "word")
      File.write(File.join(@fake, "iam"), "secrets live-blocked-words serviceAccount:hicoach-live-run@hicoach-live.iam.gserviceaccount.com reader\n", mode: "a")
      6.times { write("things/monitoring_policies--HiCoach #{_1}", "") }
      NIGHT_KEYS.each { write("values/#{_1}", "SECRET-#{_1}") }
      %w[live rehearsal].each { write("github/#{_1}/setup.sh", ROOT.join("deploy/#{_1}/setup.sh").read) }
      Dir.mktmpdir.tap { |kept| FileUtils.cp_r("#{@fake}/.", kept) }
    end
    FileUtils.rm_rf(Dir.children(@fake).map { File.join(@fake, _1) })
    FileUtils.cp_r("#{@@ready}/.", @fake)
    FileUtils.cp(ROOT.join("deploy/rehearsal/setup.sh"), File.join(@home, "rehearsal.sh"))
  end
  Minitest.after_run { FileUtils.rm_rf(@@ready) if defined?(@@ready) }

  def missing(said) = said.lines.grep(/\AMISSING/)

  test "with everything there it says READY last, what only a person can see, and the version for the paper" do
    write("calls", "")
    said, well = run_it("ready")

    assert well, said
    assert_empty missing(said)
    looks = said.lines.grep(/\Alook /)
    assert_operator looks.size, :>=, 14
    assert_match(/\AREADY, once you have looked at the #{looks.size} lines/, said.lines.last)
    assert_match(/^ready +The version that is live. Write it on paper: #{VERSION}$/, said)
    assert_match(/^ready +"Find a coach" is closed until the night$/, said)
    assert_match(/^ready +The database's last backup that worked is 20 hours old$/, said)
  end

  test "it changes nothing at Google and shows no key" do
    write("calls", "")
    said, = run_it("ready")

    asked = File.read(File.join(@fake, "calls")).lines
    assert_operator asked.size, :>, 40
    changes = asked.reject { _1.match?(/ (describe|list|ls|read|get-iam-policy|list-configs) /) }
    assert_empty changes
    Dir[File.join(@fake, "values/*")].map { File.read(_1).strip }.each { |secret| assert_not_includes said, secret if secret.length > 8 }
  end

  test "each thing that isn't there is named, once in its place and once at the end, with what to do" do
    { "Airwallex's keys" => [ -> { remove("values/live-airwallex-api-key") }, /No keys for Airwallex\. Run: bash live.sh keys/ ],
      "the webhook's key" => [ -> { write("things/waiting", "") }, /The webhook's key is only a stand-in\. Run: bash live.sh keys webhook/ ],
      "the email login" => [ -> { remove("values/live-smtp-password") }, /No email login\. Run/ ],
      "the word list" => [ -> { remove("values/live-blocked-words") }, /No list of offensive words\. Run/ ],
      "the release" => [ -> { remove("web.json") }, %r{The web server isn't released\. It is in docs/deploy/live.md, step 4} ],
      "hicoach.app" => [ -> { write("dns", File.read(File.join(@fake, "dns")).gsub(/^hicoach.app A+ .*\n/, "")) }, %r{hicoach.app hasn't moved\. It is in docs/deploy/live.md, step 5} ],
      "the test app's own address" => [ -> { remove("test-site.json") }, /The test app is still at coach.hicoach.app.* Do it in the week before/ ],
      "the alerts" => [ -> { remove("things/monitoring_policies--HiCoach 5") }, /5 of the six alerts are there\. Run: bash live.sh watch/ ],
      "the place for the copy" => [ -> { remove("values/live-v1-database-url") }, /old app's last copy isn't made \( live-v1-database-url \)\. Run: bash rehearsal.sh live setup/ ],
      "the version" => [ -> { remove("web-2.json") }, /Couldn't read which version is live\. Copy it from GitHub/ ],
      "an old rehearsal.sh" => [ -> { File.write(File.join(@home, "rehearsal.sh"), "old") }, /rehearsal.sh isn't the newest\. Get it again: curl -fsSL https:.*-o rehearsal.sh/ ],
      "no rehearsal.sh" => [ -> { File.delete(File.join(@home, "rehearsal.sh")) }, /There is no rehearsal.sh in this folder\. Get it: curl/ ] }.each do |what, (break_it, words)|
      everything_ready!
      break_it.call
      said, well = run_it("ready")
      assert_not well, what
      assert_match words, missing(said).join, what
      assert_match(/^NOT READY\. Missing:$/, said, what)
      assert_match words, said.split("NOT READY. Missing:").last, what
      assert_no_match(/^READY/, said, what)
    end
  end

  test "a backup that is too old, or none, or one that Google says nothing sensible about, is missing" do
    [ 27.hours.ago.utc.iso8601, "", "soon" ].each do |at|
      said, well = run_it("ready", BACKUP_AT: at)
      assert_not well, at
      assert_match(/No backup of the last 26 hours that worked/, missing(said).join, at)
    end
  end

  test "Find a coach that is open already is missing, as people who join would be deleted" do
    said, well = run_it("explore", "open", typed: "yes")
    assert well, said
    said, well = run_it("ready")
    assert_not well
    assert_match(/"Find a coach" is open on hicoach.app\. .*bash live.sh explore closed/, missing(said).join)
  end

  test "no answer never counts as ready" do
    said, well = run_it("ready", FAIL_ALL: "hicoach-live")
    assert_not well
    assert_no_match(/^READY/, said)

    [ "secrets describe", "backups list", "revisions describe", "policies list", "certificates describe", "logging read" ].each do |asked|
      said, well = run_it("ready", FAIL_ALL: asked)
      assert_not well, asked
      assert_predicate missing(said), :any?, asked
    end
  end

  test "once the code is private GitHub doesn't give the newest script, and that is for a person to see" do
    remove("github/rehearsal/setup.sh")
    said, well = run_it("ready")
    assert well, said
    assert_match(/^look +Is rehearsal.sh today's\?/, said)
  end

  test "without the saved cards or the photos the night can go on, and it says which message must have gone out" do
    assert_match(/No list of saved cards was found here.*"The card didn't move" went to everybody/, run_it("ready").first)
    write("values/live-v1-cards-list", "list")
    assert_match(/list of saved cards is there\. "The card moved" went to the people in it/, run_it("ready").first)
  end
end
