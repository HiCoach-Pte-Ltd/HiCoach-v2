namespace :airwallex do
  desc "Test server only: try on Airwallex's test site that nothing is charged, refunded or paid out twice"
  task checks: :environment do
    $stdout.sync = true # so that Google's log keeps the lines in order
    Payments::SandboxChecks.new.call
  rescue Payments::SandboxChecks::Refused => e
    abort "Not run: #{e.message}"
  end
end
