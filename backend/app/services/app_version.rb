# The app's "Update required" screen (spec, "The app", "Update required"): whether a phone's HiCoach is
# older than the oldest version HiCoach still supports, and the words and store link the screen shows.
# The server decides and the app shows the answer. Whatever can't be read (the version, the platform, the
# oldest version itself) asks for no update, so a mistake never locks anyone out.
module AppVersion
  TITLE = "Update HiCoach".freeze
  LINE = "This version of HiCoach is no longer supported. Update to keep using it.".freeze
  # The store links are the live listings, the ones hicoach.app offers (Student::AppOffer).
  # shortcut: set by a Cloud Run variable, move it to the admin panel when staff need to raise it without a deploy
  STORES = {
    "ios" => { oldest: "MIN_APP_VERSION_IOS", button_label: "Update on the App Store", store_url: Student::AppOffer::APP_STORE_URL },
    "android" => { oldest: "MIN_APP_VERSION_ANDROID", button_label: "Update on Google Play", store_url: Student::AppOffer::PLAY_URL }
  }.freeze
  # A version name as the stores take it: numbers and dots ("2.1.0").
  NAME = /\A\d+(\.\d+)*\z/

  # platform: "ios" or "android". version: "1.4.0" or "1.4.0 (57)", as the app writes it; the build number
  # in brackets isn't compared.
  def self.check(platform:, version:)
    store = STORES[platform]
    return { update_required: false } unless store && older?(version, ENV[store[:oldest]])

    { update_required: true, title: TITLE, line: LINE, **store.slice(:button_label, :store_url) }
  end

  def self.older?(version, oldest)
    sent = read(version.is_a?(String) ? version[/\S+/] : nil)
    oldest = read(oldest.to_s.strip)
    sent.present? && oldest.present? && sent < oldest
  end

  def self.read(name) = NAME.match?(name.to_s) ? Gem::Version.new(name) : nil
end
