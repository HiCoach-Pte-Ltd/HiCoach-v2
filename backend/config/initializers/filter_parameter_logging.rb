# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc,
  # Apple's web sign-in callback (Android): authorization code and the first-sign-in name blob.
  :code, /\Auser\z/,
  # hicoach.app's Google sign-in sends the ID token as `credential`; `confirmation` is the sealed note
  # of a sign-in that waits for an emailed code (Identity::SignInCode).
  :credential, :confirmation,
  # The live connection's ticket (wss://.../cable?ticket=...).
  :ticket,
  # What opens something by itself: a calendar file's address (?t=), the note Google Calendar's page hands back
  # (?state=), and the signed address of a private file a page sends the browser on to (?X-Goog-Signature=).
  /\At\z/, /\Astate\z/, :signature,
  # A coach's bank account (it goes to Airwallex and is kept nowhere in HiCoach).
  :account_number, :account_name,
  # What someone typed to search for a place, which can be a home address, or for a person.
  /\Aq\z/, /\Aquery\z/,
  # Who a person or a child is, how to reach them, and where a lesson or a coach's trip is.
  /name/, /birth_year/, /whatsapp/, /mobile/, /location/, /\Atrips_start_from\z/,
  # What people write: a lesson's title ("Chloe's backhand"), chat messages, notes (a coach's private one too),
  # reviews, and why they cancel or report.
  /\Atitle\z/, /\Atext\z/, /note/, /\Awords\z/, /\Areason\z/, /\Adetail\z/,
  # The times an iPhone says its person is busy (PhoneCalendars): only times are taken, and none is logged.
  /\Aspans\z/,
  # The events of an iPhone's HiCoach calendar (PhoneCalendars.sync): their titles, places and notes.
  /\Aevents\z/,
  # What a message from Airwallex is about (Payments::Webhook): it can hold a card's last digits, a phone or an address.
  /\Adata\z/
]

# The Apple callback redirects to an intent URL that repeats those values in its query.
Rails.application.config.filter_redirect << %r{\Aintent://callback}
