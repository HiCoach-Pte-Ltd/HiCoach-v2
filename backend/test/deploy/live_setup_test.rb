require "test_helper"
require "open3"
require "tmpdir"

# deploy/live/setup.sh makes the live server, and Joshua runs it once, on Google Cloud, where nobody can try it first.
# Here it runs against a stand-in for Google Cloud (test/support/fake_cloud) that refuses to make a thing twice.
class LiveSetupTest < ActiveSupport::TestCase
  ROOT = Rails.root.join("..")
  SCRIPT = ROOT.join("deploy/live/setup.sh")
  WORKFLOW = ROOT.join("docs/deploy/live-workflow.yml")
  PAGE = ROOT.join("docs/deploy/live.md")
  TYPED = %w[CLIENTID12345 APIKEY1234567890123456789 whsec_1234567890abcdef AKIA1234567890123456 SmtpPass1234567890123456/+=].freeze
  YES = ([ "yes" ] + TYPED).join("\n").freeze
  DOOR = "203.0.113.9"
  DOOR6 = "2001:db8:0:9::"

  setup do
    @fake = Dir.mktmpdir
    @home = Dir.mktmpdir
  end
  teardown { [ @fake, @home ].each { FileUtils.rm_rf(_1) } }

  # Runs the script and returns what it said and whether it went well.
  def run_it(*words, typed: "", **env)
    path = "#{Rails.root.join('test/support/fake_cloud')}:#{ENV['PATH']}"
    said, status = Open3.capture2e({ "PATH" => path, "FAKE" => @fake, "PAUSE" => "0", "HOME" => @home }.merge(env.transform_keys(&:to_s)),
                                   "bash", SCRIPT.to_s, *words, stdin_data: "#{typed}\n")
    [ said, status.success? ]
  end

  # A live server as "make" leaves it. Made once, then copied: the stand-in takes some seconds.
  def made!
    @@made ||= run_it("make", typed: YES).then { |said, well| well ? Dir.mktmpdir.tap { FileUtils.cp_r("#{@fake}/.", _1) } : flunk(said) }
    FileUtils.cp_r("#{@@made}/.", @fake)
  end
  Minitest.after_run { FileUtils.rm_rf(@@made) if defined?(@@made) }

  def kept(name) = File.join(@fake, name).then { File.exist?(_1) ? File.read(_1) : "" }
  def write(name, text) = File.write(File.join(@fake, name), text)
  # The commands given, without the backslashes that printf %q puts before commas and the like.
  def calls = kept("calls").delete("\\")
  def made = Dir.children(File.join(@fake, "things")).sort
  def values = Dir[File.join(@fake, "values/*")].to_h { [ File.basename(_1), File.read(_1) ] }

  # GoDaddy's records are in, and the first release is done with the jobs off.
  def release!(**changes)
    records = %w[hicoach.app www.hicoach.app api.hicoach.app admin.hicoach.app].map { "_acme-challenge.#{_1} CNAME #{_1}.authorize.certificatemanager.goog." }
    write("dns", (records + %w[api admin].flat_map { [ "#{_1}.hicoach.app A #{DOOR}", "#{_1}.hicoach.app AAAA #{DOOR6}" ] }).join("\n") + "\n")
    settings = { AIRWALLEX_LIVE: "1", WEB_BASE_URL: "https://hicoach.app", ADMIN_HOST: "admin.hicoach.app", LOAD_BALANCER_IPS: "#{DOOR},#{DOOR6}/64" }.merge(changes)
    write("web.json", { metadata: { annotations: { "run.googleapis.com/ingress": "internal-and-cloud-load-balancing" } },
                        spec: { template: { spec: { containers: [ { env: settings.map { |name, value| { name:, value: } } } ] } } } }.to_json)
  end

  test "one command makes everything, and ends with a list that has nothing red" do
    said, well = run_it("make", typed: YES)

    assert well, said
    assert_match(/ right, 0 red, /, said)
    assert_match(/^A +api +#{DOOR}\nA +admin +#{DOOR}\nNot now: .*first release\.\nAAAA +api +#{DOOR6}\nAAAA +admin +#{DOOR6}$/, said)
    assert_match(/^CNAME +_acme-challenge\.www +www\.hicoach\.app\.authorize\.certificatemanager\.goog$/, said)
    assert_includes made, "sql_instances--hicoach-live"
    # Two addresses, each with its rule for https and for http, to the same place.
    { "" => "IPV4", "-v6" => "IPV6" }.each do |v6, version|
      assert_match(/compute addresses create hicoach-live#{v6} --global --ip-version=#{version} /, calls)
      assert_match(/forwarding-rules create hicoach-live-https#{v6} .*--address=hicoach-live#{v6} --target-https-proxy=hicoach-live --ports=443 /, calls)
      assert_match(/forwarding-rules create hicoach-live-http#{v6} .*--address=hicoach-live#{v6} --target-http-proxy=hicoach-live-http --ports=80 /, calls)
    end
    # One machine, with the backups and the protection of the page.
    assert_match(/sql instances create hicoach-live .*--availability-type=zonal .*--database-flags=max_connections=200,log_error_verbosity=terse,log_min_error_statement=panic .*--retained-backups-count=14 .*--retained-transaction-log-days=7 .*--deletion-protection/, calls)
    # The bill's email is there before the first part that costs money.
    assert_operator calls.index("budgets create"), :<, calls.index("sql instances create")
  end

  test "it releases nothing and switches no job on" do
    made!

    assert_no_match(/run (deploy|jobs|worker-pools (deploy|update))/, calls)
  end

  test "nothing is made without a yes" do
    said, well = run_it("make", typed: "no")

    assert_not well
    assert_match(/Nothing was made/, said)
    assert_equal [ "projects--hicoach-app" ], made
  end

  # Each command that makes something fails the first time: before Google did it, or after, with the answer lost. The
  # same command is pasted until it finishes. FAKE_CLOUD_STEPS=1 stops at every step in turn (a minute or two); the
  # suite's own run stops at every twelfth, in two
  # different places.
  test "stopped at a step, the same command goes on from there and makes nothing twice" do
    every = Integer(ENV.fetch("FAKE_CLOUD_STEPS", 12))
    2.times do |shift|
      FileUtils.rm_rf(Dir.children(@fake).map { File.join(@fake, _1) })
      keys = nil
      stops = 0
      loop do
        said, well = run_it("make", typed: YES, FAIL_EVERY: every.to_s, FAIL_SHIFT: shift.to_s)
        break assert_match(/ right, 0 red, /, said) if well

        stops += 1
        assert_operator stops, :<, 150, said
        assert_match(/STOPPED/, said)
        assert_empty keys.to_a - values.to_a, "a key was replaced"
        keys = values
      end
      assert_operator stops, :>=, 50 / every
      assert_empty kept("twice")
      # Half of a pair that was typed or copied is asked for again. A key made here is never given a second value.
      assert_empty kept("replaced").split - %w[live-airwallex-client-id live-smtp-address live-smtp-username]
    end
  end

  test "an answer from Google that isn't a clear no never makes a thing or replaces a key" do
    made!
    before = values
    said, well = run_it("make", typed: YES, FAIL_ALL: "versions describe latest --secret=live-ar-primary-key")

    assert_not well
    assert_match(/didn't say whether something is there/, said)
    assert_equal before, values
  end

  test "no key is ever shown, or typed on a command line" do
    said, = run_it("make", typed: YES)
    again, well = run_it("make", typed: "yes")
    assert well, again
    checked, = run_it("check")

    everything = [ said, again, checked, kept("calls-curl") ].join
    values.except("live-smtp-address").each { |name, value| assert_not_includes everything, value, name }
    # The database's password is the one exception on a command line, and gcloud's own log of it is off.
    values.except("live-smtp-address", "live-database-password").each { |name, value| assert_not_includes calls, value, name }
    assert_match(/^export CLOUDSDK_CORE_DISABLE_FILE_LOGGING=1/, SCRIPT.read)
    assert_equal TYPED.sort, values.slice("live-airwallex-client-id", "live-airwallex-api-key", "live-airwallex-webhook-secret",
                                          "live-smtp-username", "live-smtp-password").values.sort
  end

  test "keys can wait, and what waits is said" do
    said, well = run_it("make", typed: "yes\n\n\n")

    assert well, said
    assert_match(/later +No keys for Airwallex/, said)
    assert_match(/later +The webhook's key is only a stand-in/, said)
    assert_match(/\A\h{64}\z/, values["live-airwallex-webhook-secret"])
    assert_not values.key?("live-airwallex-api-key")

    said, well = run_it("keys", typed: TYPED.join("\n"))
    assert well, said
    assert_equal "APIKEY1234567890123456789", values["live-airwallex-api-key"]
    assert_equal "whsec_1234567890abcdef", values["live-airwallex-webhook-secret"]
    assert_match(/OK +The webhook's key is there/, run_it("check").first)
  end

  test "the sandbox's keys are refused and not kept" do
    said, = run_it("make", typed: "yes\nsandboxid123\nsandboxkey1234567890123\n\n\n\n")

    assert_match(/Airwallex refused these two/, said)
    assert_not values.key?("live-airwallex-client-id")
    assert_not values.key?("live-airwallex-api-key")
  end

  test "the email login is the test site's, when it has one" do
    FileUtils.mkdir_p(File.join(@fake, "values"))
    %w[address username password].each { File.write(File.join(@fake, "values/hicoach-app,staging-smtp-#{_1}"), "made-up-#{_1}") }
    said, well = run_it("make", typed: ([ "yes" ] + TYPED.first(3)).join("\n"))

    assert well, said
    assert_equal "made-up-password", values["live-smtp-password"]
  end

  test "the web server may read its own keys and not the ones for v1's copy" do
    made!
    run_it("keys")
    FileUtils.touch(File.join(@fake, "things/secrets--live-copy-private-key"))
    run_it("keys", typed: "\n\n\n")

    assert_match(/^secrets live-secret-key-base serviceAccount:hicoach-live-run@/, kept("iam"))
    assert_no_match(/live-copy-private-key/, kept("iam"))
  end

  test "the list tells whether the server may keep and show photos" do
    made!
    roles = kept("iam")
    assert_match(/OK +The server may keep and show photos and videos/, run_it("check").first)

    { "keep" => /storage.objectAdmin/, "show" => /serviceAccountTokenCreator/, "keep or show" => /storage.objectAdmin|serviceAccountTokenCreator/ }.each do |cannot, role|
      write("iam", roles.lines.grep_v(role).join)
      said, well = run_it("check")
      assert_not well
      assert_match(/RED +The server may not #{cannot} photos and videos/, said)
    end
  end

  test "the pictures of IDs have a place of their own that keeps nothing deleted, and the list tells when it does" do
    made!
    assert_match(%r{buckets create gs://hicoach-live-ids .*--public-access-prevention --soft-delete-duration=0}, calls)
    assert_match(%r{buckets update gs://hicoach-live-ids --cors-file=}, calls)
    assert_match(/OK +The place for the pictures of coaches' IDs is there, private, and keeps nothing/, run_it("check").first)

    said, well = run_it("check", KEEPS_DELETED: "604800")
    assert_not well
    assert_match(/RED +Google keeps deleted pictures of IDs/, said)
  end

  test "the list is green after a good release, and red for each thing that would hurt" do
    made!
    release!
    said, well = run_it("check")
    assert well, said
    assert_match(/OK +The jobs are OFF/, said)
    assert_match(/OK +The server sees each visitor's own address/, said)

    { { SEEN: DOOR } => /RED +The server takes every visitor for the front door/,
      { SEEN6: "Started GET \"/\" for 2001:db8:0:9::1" } => /RED +The server takes visitors who come by IPv6 for the front door/,
      { LINK_FILE: "{}" } => /RED +Through the front door: .*assetlinks.json doesn't name the app/,
      { DATABASE_IS: "RUNNABLE False True True ZONAL" } => /RED +The database runs, but its backups/ }.each do |env, line|
      said, well = run_it("check", **env)
      assert_not well
      assert_match line, said
    end

    release!(HICOACH_STAGING: "1", AIRWALLEX_LIVE: "0")
    said, = run_it("check")
    assert_match(/RED +The web server's settings: HICOACH_STAGING is set and must not be; AIRWALLEX_LIVE is not 1/, said)

    release!
    write("pages", "https://hicoach.app/about 404\n")
    said, = run_it("check")
    assert_match(%r{RED +Through the front door: /about answers 404; Don't move hicoach.app yet}.source.then { Regexp.new(_1.sub("404;", "404;\\.?")) }, said)
  end

  # A phone on IPv6 goes where the AAAA record says, whatever the A record says.
  test "the list tells whether both addresses of hicoach.app lead to the front door" do
    made!
    { [ DOOR, DOOR6 ] => /OK +hicoach.app has moved/, [ DOOR, nil ] => /later +hicoach.app has moved, and has no AAAA record yet/,
      [ DOOR, "2001:db8:7::1" ] => /RED +hicoach.app is half moved/, [ "198.51.100.1", DOOR6 ] => /RED +hicoach.app is half moved/,
      [ "198.51.100.1", "2001:db8:7::1" ] => /later +hicoach.app hasn't moved/ }.each do |(four, six), line|
      release!
      File.open(File.join(@fake, "dns"), "a") { |dns| dns.puts "hicoach.app A #{four}", ("hicoach.app AAAA #{six}" if six) }
      assert_match line, run_it("check").first
    end

    release!(LOAD_BALANCER_IPS: DOOR)
    assert_match(%r{RED +The web server's settings: LOAD_BALANCER_IPS is not #{DOOR},#{DOOR6}/64}, run_it("check").first)
    write("dns", kept("dns").sub("api.hicoach.app AAAA #{DOOR6}", "api.hicoach.app AAAA 2001:db8:7::1"))
    assert_match(/RED +GoDaddy: the AAAA record api is 2001:db8:7::1. It must be #{DOOR6}/, run_it("check").first)
  end

  # What "check" asks of the running server is what the release gives it.
  test "the release draft tells the server both addresses of the front door, the second as a range" do
    assert_includes WORKFLOW.read, 'LOAD_BALANCER_IPS=$address,$address6/64"'
  end

  # Until the night a visitor who presses "Find a coach" would join, and be deleted when v2 is emptied.
  test "Find a coach is closed until it is opened, and making everything again leaves it open" do
    made!
    release!
    said, = run_it("check")
    assert_match(/later +"Find a coach" is closed/, said)
    write("pages", "https://hicoach.app/explore 200\n")
    assert_match(%r{RED +Through the front door: /explore answers 200;}, run_it("check").first)
    FileUtils.rm(File.join(@fake, "pages"))

    said, well = run_it("explore", "open")
    assert well, said
    assert_match(/OK +"Find a coach" is open/, run_it("check").first)
    said, well = run_it("make", typed: "yes")
    assert well, said
    assert_match(/OK +"Find a coach" is open/, said)

    run_it("explore", "closed")
    assert_match(/later +"Find a coach" is closed/, run_it("check").first)
  end

  test "the sixth alert waits for the jobs, and a second run adds a person to all" do
    made!
    release!
    said, well = run_it("watch", typed: "one@example.sg\n")
    assert well, said
    assert_match(/Five of the six/, said)

    FileUtils.touch(File.join(@fake, "jobs-on"))
    said, well = run_it("watch", typed: "one@example.sg\ntwo@example.sg")
    assert well, said
    assert_equal 6, made.count { _1.start_with?("monitoring_policies--HiCoach") }
    assert_empty kept("twice")
    assert_match(/policies update .*one@example.sg,.*two@example.sg/, calls)
  end

  test "taking it away asks first, and refuses once hicoach.app is served from it" do
    made!
    said, = run_it("take-away", typed: "yes")
    assert_match(/Nothing was deleted/, said)

    [ "hicoach.app A #{DOOR}\n", "hicoach.app A 198.51.100.1\nhicoach.app AAAA #{DOOR6}\n" ].each do |served|
      write("dns", served)
      said, well = run_it("take-away", typed: "DELETE HICOACH LIVE")
      assert_not well
      assert_match(/would take HiCoach off the internet/, said)
      assert_includes made, "sql_instances--hicoach-live"
    end

    write("dns", "hicoach.app A 198.51.100.1\n")
    said, well = run_it("take-away", typed: "DELETE HICOACH LIVE")
    assert well, said
    assert_not_includes made, "projects--hicoach-live"
    assert_equal 4, kept("iam-removed").lines.size
  end

  # The look at hicoach.app is what keeps the real HiCoach from being deleted, so no answer never counts as "not here".
  test "taking it away stops when it can't see whether hicoach.app is served from it" do
    made!
    write("dns", "hicoach.app A #{DOOR}\n")
    { "addresses describe" => /didn't say whether something is there/, "projects describe hicoach-live" => /shows no project hicoach-live to this sign-in, so nothing was deleted/ }.each do |failing, words|
      said, well = run_it("take-away", typed: "DELETE HICOACH LIVE", FAIL_ALL: failing)
      assert_not well
      assert_match words, said
    end

    [ "", "hicoach.app AAAA 2001:db8:7::1\n" ].each do |answers|
      write("dns", answers)
      said, well = run_it("take-away", typed: "DELETE HICOACH LIVE")
      assert_not well
      assert_match(/Couldn't see whether hicoach.app is served from here. Nothing was deleted/, said)
    end
    assert_includes made, "projects--hicoach-live"
    assert_includes made, "sql_instances--hicoach-live"
    assert_no_match(/ delete /, calls)
  end

  # PROJECT may be left over in that shell from something else, and hicoach-app is the test site, Firebase and the website.
  test "every command refuses another project, and asks Google nothing" do
    words = SCRIPT.read[/^#   bash live\.sh make.*?^[#]$/m].scan(/bash live\.sh ([a-z-]+)/).flatten
    assert_operator words.size, :>=, 10
    (words + [ "" ]).product(%w[hicoach-app hicoach-rehearsal hicoach-livery hicoach-live-]).each do |word, project|
      said, well = run_it(*[ word ].compact_blank, typed: "yes\nDELETE HICOACH LIVE", PROJECT: project)
      assert_not well, word
      assert_match(/PROJECT is set to "#{project}"/, said)
    end
    assert_empty kept("calls") + kept("calls-curl")
    assert_match(/shows no project hicoach-live-two /, run_it("take-away", PROJECT: "hicoach-live-two").first)
  end

  test "the test copy of the database is the only thing restore-done deletes" do
    made!
    said, well = run_it("restore-test")
    assert well, said
    assert_match(/RED +The test copy of the database is still there/, run_it("check").first)
    run_it("restore-done")

    assert_not_includes made, "sql_instances--hicoach-restore-test"
    assert_includes made, "sql_instances--hicoach-live"
  end

  test "every page and folder of the website is on the front door's list" do
    list = SCRIPT.read[/^WEBSITE_PATHS=\((.*?)\)/m, 1].scan(/"([^"]+)"/).flatten
    site = ROOT.join("website/public")
    pages = Dir[site.join("*")].select { File.file?(_1) }.map { "/#{File.basename(_1)}" } - [ "/404.html" ]
    plain = pages.grep(/\.html\z/).map { _1.delete_suffix(".html") } - [ "/index" ]
    pages += [ "/", *plain, *plain.map { "#{_1}/" } ]
    folders = Dir[site.join("assets/*")].map { "/assets/#{File.basename(_1)}/*" }

    assert_operator pages.size, :>=, 15
    assert_empty (pages + folders) - list
  end

  # A setting the page doesn't name is one nobody gives the live server.
  test "every setting the code reads is named on the live server's page" do
    code = %w[app config lib db bin].flat_map { Dir[Rails.root.join(_1, "**/*")] }.select { File.file?(_1) && _1.match?(/\.(rb|rake|yml|erb)\z|\/bin\//) }
    code -= %w[test development].map { Rails.root.join("config/environments/#{_1}.rb").to_s }
    read = []
    elsewhere = []
    code.each do |file|
      File.readlines(file).each do |line|
        line = line.sub(/(^|\s)#(?!\{).*/, "")
        read += line.scan(/\bENV(?:\[|\.fetch\(|\.values_at\(|\.key\?\()\s*((?:"[A-Z0-9_]+"(?:,\s*)?)+)/).flatten.flat_map { _1.scan(/[A-Z][A-Z0-9_]+/) }
        elsewhere << File.basename(file) if line.match?(/\bENV\b(?!\[\s*"|\.(fetch|values_at|key\?)\(\s*")/)
      end
    end
    # These read a setting by a name they are given. The names, by hand:
    assert_equal %w[client_ids.rb contact_scrub.rb files.rb rehearsal_site.rb sandbox_checks.rb server_settings.rb v1_import.rake], elsewhere.uniq.sort
    read += %w[GOOGLE_CLIENT_IDS APPLE_CLIENT_IDS HICOACH_REHEARSAL_DATABASE V1_KEEP_EMAILS HICOACH_STAGING AIRWALLEX_LIVE AIRWALLEX_CLIENT_ID AIRWALLEX_API_KEY] +
            ServerSettings::EVERYWHERE + ServerSettings::LIVE

    assert_operator read.uniq.size, :>=, 50
    page = PAGE.read
    assert_empty read.uniq.reject { page.include?("`#{_1}`") }, "docs/deploy/live.md, \"Every setting and key\", has to say what the live server gets for each"
  end

  # The server refuses to start without these, and every one of them has to come from the release.
  test "the release draft gives the server every setting it won't start without" do
    draft = WORKFLOW.read
    given = draft.scan(/[|^]([A-Z][A-Z0-9_]+)=/).flatten + draft.scan(/^ +must ([A-Z0-9_]+) /).flatten

    assert_empty (ServerSettings::EVERYWHERE + ServerSettings::LIVE + [ "AIRWALLEX_LIVE" ]) - given
    assert_empty ServerSettings::NOT_LIVE & given
  end

  # The draft's own shell steps, by name, against the stand-in. Returns what the last one said, whether it went well, and
  # the run's summary.
  def workflow(*names, **env)
    draft = YAML.load(WORKFLOW.read)
    steps = draft["jobs"]["backend"]["steps"].index_by { _1["name"] }
    files = %w[GITHUB_STEP_SUMMARY GITHUB_OUTPUT GITHUB_ENV].to_h { |name| [ name, File.join(@fake, name).tap { |file| File.write(file, "") } ] }
    path = "#{Rails.root.join('test/support/fake_cloud')}:#{ENV['PATH']}"
    said = well = nil
    names.each do |name|
      said, status = Open3.capture2e(draft["env"].merge(files, { "PATH" => path, "FAKE" => @fake }, env.transform_keys(&:to_s)), "bash", "-e", "-c", steps.fetch(name)["run"], chdir: @home)
      break unless (well = status.success?)
    end
    [ said, well, File.read(files["GITHUB_STEP_SUMMARY"]), File.read(files["GITHUB_OUTPUT"]) ]
  end

  # For a wrong charge each minute counts, and whatever fails later must not leave the jobs on.
  test "a release with the jobs off takes them away before anything else" do
    steps = YAML.load(WORKFLOW.read)["jobs"]["backend"]["steps"]
    assert_equal [ "The jobs off", "Which version" ], steps.select { _1["run"] }.first(2).pluck("name")
    assert_equal "inputs.jobs == 'off'", steps.find { _1["name"] == "The jobs off" }["if"]
    assert_equal "inputs.jobs != 'off'", steps.find { _1["name"] == "The jobs worker" }["if"]

    write("jobs-on", "")
    2.times do # pressed again, there is nothing left to take away
      said, well, summary = workflow("The jobs off")
      assert well, said
      assert_match(/Jobs: OFF/, summary)
      assert_not File.exist?(File.join(@fake, "jobs-on"))
    end
    assert_equal 1, calls.scan("worker-pools delete hicoach-live-jobs").size
  end

  test "a red release with the jobs off says whether they may still be on, and how to see it" do
    last = YAML.load(WORKFLOW.read)["jobs"]["backend"]["steps"].last
    assert_equal "(failure() || cancelled()) && inputs.jobs == 'off'", last["if"]
    assert_equal "${{ steps.jobs_off.outcome }}", last["env"]["ENDED"]

    write("jobs-on", "")
    said, well, summary = workflow("The jobs off", FAIL_ALL: "worker-pools delete")
    assert_not well, said
    assert_empty summary

    [ "failure", "skipped", "cancelled", "" ].each do |off|
      _, _, summary = workflow(last["name"], ENDED: off)
      assert_match(/MAY STILL BE ON.*api\.hicoach\.app\/up\/jobs/m, summary)
    end
    _, _, summary = workflow(last["name"], ENDED: "success")
    assert_match(/were switched off.*api\.hicoach\.app\/up\/jobs/m, summary)
    assert_no_match(/STILL BE ON/, summary)
  end

  # An old jobs worker on the new database can lose or miscount money (docs/deploy/releases.md).
  test "a release stops the old jobs before the database changes, and starts the new ones after the web server" do
    steps = YAML.load(WORKFLOW.read)["jobs"]["backend"]["steps"]
    order = [ "The old jobs stop", "Prepare the database", "The web server", "The jobs worker" ]
    assert_equal order, steps.pluck("name") & order
    assert_equal "inputs.jobs != 'off'", steps.find { _1["name"] == "The old jobs stop" }["if"]

    write("pages", "https://api.hicoach.app/up/jobs 200")
    settings = { VERSION: "a" * 40, SETTINGS: "x", SECRETS: "x", JOBS: "as they are" }
    write("jobs-on", "")
    said, well, = workflow("The old jobs stop")
    assert well, said
    assert_not File.exist?(File.join(@fake, "jobs-on"))
    assert_equal "JOBS_WERE_ON=1\n", kept("GITHUB_ENV")
    said, well, summary = workflow("The jobs worker", **settings, JOBS_WERE_ON: "1")
    assert well, said
    assert_match(/Jobs: on, and running/, summary)

    # Jobs that were off stay off, unless "on" is asked for.
    workflow("The old jobs stop")
    assert_empty kept("GITHUB_ENV")
    assert_match(/still OFF/, workflow("The jobs worker", **settings)[2])
    assert_match(/Jobs: on, and running/, workflow("The jobs worker", **settings, JOBS: "on")[2])
  end

  test "a red release that stopped the jobs says so, and how to start them" do
    step = YAML.load(WORKFLOW.read)["jobs"]["backend"]["steps"].find { _1["name"] == "Say that the jobs are off, when the run is red" }
    assert_equal "(failure() || cancelled()) && inputs.jobs != 'off' && env.JOBS_WERE_ON == '1' && env.JOBS_BACK != '1'", step["if"]
    _, _, summary = workflow(step["name"])
    assert_match(/THE JOBS ARE OFF.*with the jobs `on`.*within 20 hours.*Don't press GitHub's Re-run/, summary)
    assert_match(%r{old ones may still be running, and charging: look at https://api.hicoach.app/up/jobs}, summary)
  end

  # Otherwise nothing is charged and nobody is reminded until somebody reads the red run.
  test "when the database can't be prepared, the old jobs start again with the version they ran" do
    again = "The old jobs start again, when the database step stopped"
    steps = YAML.load(WORKFLOW.read)["jobs"]["backend"]["steps"]
    # Right after the database and before the new web server: later, a newer server may have written what the old jobs don't know.
    assert_equal [ "Prepare the database", again, "The web server" ], steps.pluck("name").each_cons(3).find { _1[1] == again }
    assert_equal "failure() && steps.prepare.outcome == 'failure' && env.JOBS_WERE_ON == '1'", steps.find { _1["name"] == again }["if"]
    assert_equal "prepare", steps.find { _1["name"] == "Prepare the database" }["id"]

    settings = { SETTINGS: "x", SECRETS: "x" }
    write("jobs-on", "")
    write("pages", "https://api.hicoach.app/up/jobs 200")
    said, well, = workflow("The old jobs stop")
    assert well, said
    said, well, = workflow("Prepare the database", **settings, VERSION: "a" * 40, FAIL_ALL: "run jobs deploy")
    assert_not well, said
    said, well, summary = workflow(again, **settings)
    assert well, said
    assert_match(/nothing was released.*its jobs are on again/, summary)
    assert_equal "JOBS_BACK=1\n", kept("GITHUB_ENV")
    assert_match(/worker-pools deploy hicoach-live-jobs .*--image backend:the-old-one /, calls)

    # They don't answer, or Google refuses: the run must still say that the jobs are off.
    write("pages", "https://api.hicoach.app/up/jobs 503")
    assert_not workflow(again, **settings, "BASH_FUNC_sleep%%": "() { :; }")[1]
    assert_empty kept("GITHUB_ENV")
    assert_not workflow(again, **settings, FAIL_ALL: "worker-pools deploy")[1]
    assert_empty kept("GITHUB_ENV")
  end

  # A merge at 2 am must not change the code between the check and the go.
  test "without a version a release keeps the one that is live, and newest takes the test site's" do
    live, newest, broken = %w[a b c].map { _1 * 40 }
    image = ->(version) { { containers: [ { image: "asia-southeast1-docker.pkg.dev/hicoach-app/hicoach/backend:#{version}" } ] } }
    write("test-site.json", { spec: { template: { spec: image.(newest) } }, status: { latestCreatedRevisionName: "t-2", latestReadyRevisionName: "t-2" } }.to_json)

    write("versions", [ live, newest, broken ].map { { tag: "projects/hicoach-app/tags/#{_1}" } }.to_json)

    said, well = workflow("Which version", ASKED: "")
    assert_not well
    assert_match(/For the first release type newest/, said)
    assert_match(/version=#{newest}$/, workflow("Which version", ASKED: "newest").last)

    # The last release didn't start, so visitors still get the one before.
    write("web.json", { spec: { template: { spec: image.(broken) } }, status: { latestCreatedRevisionName: "w-2", latestReadyRevisionName: "w-1", traffic: [ { revisionName: "w-1", percent: 100 }, { revisionName: "w-2", tag: "x" } ] } }.to_json)
    write("w-1.json", { spec: image.(live) }.to_json)
    assert_match(/version=#{live}$/, workflow("Which version", ASKED: "").last)

    write("w-1.json", { metadata: { annotations: { "client.knative.dev/user-image": "x/backend:#{live}" } }, spec: { containers: [ { image: "x/backend@sha256:#{'d' * 64}" } ] } }.to_json)
    assert_match(/version=#{live}$/, workflow("Which version", ASKED: "").last)

    write("w-1.json", { spec: { containers: [ { image: "x/backend@sha256:#{'d' * 64}" } ] } }.to_json)
    [ "", "a" * 39, "main" ].each do |asked|
      said, well, _, output = workflow("Which version", ASKED: asked)
      assert_not well, asked
      assert_match(/Type its 40 letters and numbers/, said)
      assert_empty output
    end
    assert_match(/version=#{broken}$/, workflow("Which version", ASKED: broken).last)

    # One letter wrong, or Google didn't answer: the run stops here, before "The old jobs stop".
    names = YAML.load(WORKFLOW.read)["jobs"]["backend"]["steps"].pluck("name")
    assert_operator names.index("Which version"), :<, names.index("The old jobs stop")
    said, well, _, output = workflow("Which version", ASKED: "#{'a' * 39}b")
    assert_match(/There is no version a{39}b\. Nothing was changed/, said)
    assert_equal [ false, "" ], [ well, output ]
    _, well, _, output = workflow("Which version", ASKED: live, FAIL_ALL: "docker tags list")
    assert_equal [ false, "" ], [ well, output ]
  end

  test "addresses of personal links are left out of Google's request list, also when made twice" do
    made!
    2.times do
      name, filter = kept("exclusion").strip.split(",", 2)
      assert_equal "name=link-codes", name
      left_out = Regexp.new(filter[/requestUrl=~"(.*)"\z/, 1])
      %w[/l/a /api/v1/student/lesson_links/a /parent/a /emails/stop/a].each { assert_match left_out, "https://hicoach.app#{_1}" }
      %w[/ /explore /login /home /p/a /g/a /up/jobs].each { assert_no_match left_out, "https://hicoach.app#{_1}" }
      said, well = run_it("make", typed: "yes")
      assert well, said
    end
    FileUtils.rm(File.join(@fake, "exclusion"))
    assert_match(/RED +Addresses of personal links aren't left out/, run_it("check").first)
  end

  test "the list says early that the test app is still where the live coach app goes" do
    made!
    assert_match(/later +The test app is still at coach\.hicoach\.app/, run_it("check").first)
    site = ->(url) { write("test-site.json", JSON.pretty_generate(spec: { template: { spec: { containers: [ { env: [ { name: "COACH_APP_URL", value: url } ] } ] } } })) }
    site.("https://hicoach-coach.web.app")
    assert_match(/later +The test app is still at coach\.hicoach\.app/, run_it("check").first)
    site.("https://hicoach-coach-test.web.app")
    assert_match(/OK +The test app has an address of its own/, run_it("check").first)
    assert_match(/RED +Couldn't see where the test app is/, run_it("check", FAIL_ALL: "describe hicoach-backend-staging").first)
  end

  # The sum of the connections (test/config/connections_test.rb) counts on both.
  test "the live database allows 200 connections and there are at most 4 web servers" do
    assert_equal "200", SCRIPT.read[/^CONNECTIONS=(\d+)/, 1]
    assert_equal "4", WORKFLOW.read[/--max-instances (\d+)/, 1]
  end

  test "the release draft reads the keys the script lets the server read, and nothing of the test site's" do
    draft = WORKFLOW.read
    reads = SCRIPT.read[/^READS=\((.*?)\)/m, 1].split
    assert_equal reads.sort, draft.scan(/\blive-[a-z0-9-]+/).uniq.select { |name| reads.include?(name) || name.match?(/-(key|secret|password|id|words|salt|base|address|username)\z/) }.sort
    assert_no_match(/HICOACH_STAGING|SAMPLE_COACH_PASSWORD|SOLID_QUEUE_IN_PUMA|HICOACH_REHEARSAL|REHEARSAL_SIGN_IN|V1_KEEP_EMAILS|TEST_CARD/, draft)
    assert_not_includes YAML.load(draft)[true].keys, "push"
  end
end
