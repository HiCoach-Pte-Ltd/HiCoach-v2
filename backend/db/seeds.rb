# Seeds run in every environment (bin/ci seeds the test database), so they must be safe everywhere.
#
# Development only: the design's sample week for the coach app, anchored to this week's Saturday in
# Singapore, with the login daniel@example.sg and the password in SAMPLE_COACH_PASSWORD.
# Running it again replaces the sample data. See docs/api/README.md.
if Rails.env.development?
  password = ENV["SAMPLE_COACH_PASSWORD"].to_s
  if password.empty?
    raise "Set SAMPLE_COACH_PASSWORD to the password you want for daniel@example.sg, then run bin/rails db:seed again."
  end

  require Rails.root.join("db/seeds/sample_world")
  today = Time.use_zone("Asia/Singapore") { Time.zone.today }
  SampleWorld.load!(anchor_saturday: today.beginning_of_week + 5, coach_password: password)
  puts "Sample world loaded: sign in as daniel@example.sg with the password you set."
end
