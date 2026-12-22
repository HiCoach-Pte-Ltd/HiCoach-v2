module Admin
  # The last sign-ins and new passwords of a person, from the security log (SecurityEvent), as their admin page
  # lists them.
  module SignIns
    SHOWN = 10
    WAYS = { "google" => "Google", "apple" => "Apple", "password" => "Email and password", "password_reset" => "A code sent by email" }.freeze
    PLACES = { "app" => "The app", "web" => "hicoach.app", "admin" => "The admin panel" }.freeze
    KINDS = { "sign_in" => "Signed in", "password_changed" => "Set a new password" }.freeze

    def self.of(user) = SecurityEvent.where(user: user).order(created_at: :desc, id: :desc).limit(SHOWN)
  end
end
