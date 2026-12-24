namespace :airwallex do
  desc "Test server only: try on Airwallex's test site that nothing is charged, refunded or paid out twice"
  task checks: :environment do
    $stdout.sync = true # so that Google's log keeps the lines in order
    Payments::SandboxChecks.new.call
  rescue Payments::SandboxChecks::Refused => e
    abort "Not run: #{e.message}"
  end

  desc "After the database went back to BACK_TO (Singapore time, 2026-12-24 14:05): what Airwallex has since then that HiCoach doesn't know. It only reads"
  task lost_hours: :environment do
    $stdout.sync = true
    since = Time.zone.strptime(ENV["BACK_TO"].to_s, "%Y-%m-%d %H:%M")
    abort "Payments are off, so nothing was read." unless Payments.on?

    puts "Made at Airwallex since #{since.strftime('%-d %b %Y %H:%M')}, Singapore time, and not in HiCoach:"
    puts Payments::LostHours.new(since: since, now: Time.current).call
  rescue ArgumentError
    abort "BACK_TO must be a time like 2026-12-24 14:05. Nothing was read."
  rescue Payments::Unavailable => e
    abort "The list isn't whole, so don't use it. Airwallex: #{e.message}. Wait a minute and run it again."
  end
end
