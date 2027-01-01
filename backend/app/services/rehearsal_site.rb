# The site with a copy of the old app's real data (docs/deploy/rehearsal.md), which only Joshua opens: Google lets in no
# other account, and the site then asks for the code kept in Secret Manager. Nowhere else is there such a sign-in: the
# live server and the test site have no code, and the contact scrub's own checks (ContactScrub) must pass as well.
module RehearsalSite
  STAFF = "Rehearsal staff".freeze
  # deploy/rehearsal/setup.sh makes one of 16 characters.
  SHORTEST = 16

  def self.on?
    return false if code.length < SHORTEST

    Import::V1::ContactScrub.new(env: ENV).check_site!
    true
  rescue Import::V1::ContactScrub::Refused
    false
  end

  def self.code = ENV["REHEARSAL_SIGN_IN_CODE"].to_s.strip

  def self.code?(typed) = on? && ActiveSupport::SecurityUtils.secure_compare(typed.to_s.strip, code)

  # A staff login of its own: an import replaces the whole database, so it is made at the first sign-in after one. Found
  # by its name, as the import gives every login it finds a made-up address.
  def self.staff
    StaffMember.transaction do
      email = "rehearsal-#{SecureRandom.hex(4)}@#{StaffMember.domain}"
      StaffMember.active.joins(:user).find_by(users: { name: STAFF })&.user ||
        User.create!(name: STAFF, email: email, password: SecureRandom.base58(40), roles: %w[admin]).tap { StaffMember.create!(email: email, user: _1) }
    end
  end
end
