namespace :staging do
  # The test server (staging) only: loads the design's sample week, anchored to this week's Saturday in
  # Singapore, with the login daniel@example.sg and the password in SAMPLE_COACH_PASSWORD. It replaces the
  # sample coach's lessons, so anything tried on staging with that login starts again.
  # With ONLY_IF_MISSING=1 it changes nothing when the sample coach is already there (each deploy runs it
  # so), except to give sample lessons whose place was only typed their place on Google Maps, to let the
  # sample parent, lisa.moh@example.sg, sign in with the same password, and to point the sample photos at
  # files that exist, and to count Daniel's ID as checked, so his payouts can be tried; both ways it adds the four made-up coaches for Find a coach when they are missing.
  #   HICOACH_STAGING=1 SAMPLE_COACH_PASSWORD=... bin/rails staging:sample_week
  desc "Staging only: load the sample week for daniel@example.sg"
  task sample_week: :environment do
    raise "staging:sample_week only runs on the test server (HICOACH_STAGING=1)." unless ENV["HICOACH_STAGING"] == "1"

    require Rails.root.join("db/seeds/sample_world")
    if ENV["ONLY_IF_MISSING"] == "1" && User.exists?(email: SampleWorld::COACH_EMAIL)
      SampleWorld.let_lisa_sign_in!(ENV["SAMPLE_COACH_PASSWORD"])
      linked = SampleWorld.link_places!
      mended = SampleWorld.mend_photos!
      SampleWorld.check_daniels_id!
      coaches = SampleWorld.add_explore_coaches!
      puts "The sample week is already loaded; #{linked} of its places were put on the map, #{mended} photos mended, " \
           "#{coaches} sample coaches for Find a coach added."
      next
    end

    password = ENV["SAMPLE_COACH_PASSWORD"].to_s
    raise "Set SAMPLE_COACH_PASSWORD to the password for #{SampleWorld::COACH_EMAIL}." if password.empty?

    today = Time.use_zone("Asia/Singapore") { Time.zone.today }
    SampleWorld.load!(anchor_saturday: today.beginning_of_week + 5, coach_password: password)
    SampleWorld.nothing_ahead!
    SampleWorld.add_explore_coaches!
    puts "Sample week loaded: sign in as #{SampleWorld::COACH_EMAIL}."
  end
end
