namespace :admin do
  desc "Say who is on the admin panel's staff list"
  task staff: :environment do
    emails = StaffMember.active.order(:email).pluck(:email)
    puts emails.any? ? "On the staff list now: #{emails.join(", ")}" : "Nobody is on the staff list yet."
  end

  # The first person on the admin panel's staff list, once per environment (Joshua, 8 Dec 2026); after
  # that, staff add each other in the panel. bin/rails admin:add_staff EMAIL=joshua@hicoach.app
  desc "Put a @hicoach.app email on the admin panel's staff list"
  task add_staff: :environment do
    email = ENV.fetch("EMAIL") { abort "Give the email: bin/rails admin:add_staff EMAIL=name@#{StaffMember.domain}" }
    staff = StaffMember.active.find_by(email: email.strip.downcase) || StaffMember.create(email: email)
    abort staff.errors.full_messages.to_sentence unless staff.persisted?
    puts "#{staff.email} is on the staff list. They can sign in to the admin panel with Google."
  end

  # The first person who approves payouts, once per environment (Joshua, 9 Dec 2026); after that,
  # those who approve payouts name each other on the Staff page.
  # bin/rails admin:payout_approver EMAIL=joshua@hicoach.app
  desc "Name a @hicoach.app email as someone who approves payouts (and put it on the staff list)"
  task payout_approver: :environment do
    email = ENV.fetch("EMAIL") { abort "Give the email: bin/rails admin:payout_approver EMAIL=name@#{StaffMember.domain}" }
    staff = StaffMember.active.find_by(email: email.strip.downcase) || StaffMember.create(email: email)
    abort staff.errors.full_messages.to_sentence unless staff.persisted?
    staff.update!(approves_payouts: true)
    puts "#{staff.email} is on the staff list and can approve payouts."
  end
end
