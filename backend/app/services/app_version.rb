# The app's "Update required" screen (spec, "The app", "Update required"): whether a phone's HiCoach is
# older than the oldest version HiCoach still supports, and the words and store link the screen shows.
# The server decides and the app shows the answer. Whatever can't be read (the version, the platform) asks
# for no update, so a mistake never locks anyone out. Staff set the oldest version in the admin panel.
module AppVersion
  TITLE = "Update HiCoach".freeze
  # The second part is for a phone too old for the newer app: v2 needs Android 7 or iOS 15.
  LINE = "This version of HiCoach is no longer supported. Update to keep using it.\n\n" \
         "Can't update this phone? Students and parents can open hicoach.app in its browser. " \
         "Coaches can open coach.hicoach.app on a newer phone or a computer.".freeze
  # The store links are the live listings, the ones hicoach.app offers (Student::AppOffer).
  STORES = {
    "ios" => { phones: "iPhones", button_label: "Update on the App Store", store_url: Student::AppOffer::APP_STORE_URL },
    "android" => { phones: "Android phones", button_label: "Update on Google Play", store_url: Student::AppOffer::PLAY_URL }
  }.freeze
  # A version name as the stores take it: numbers and dots ("2.1.0").
  NAME = /\A\d+(\.\d+)*\z/

  # platform: "ios" or "android". version: "1.4.0" or "1.4.0 (57)", as the app writes it; the build number
  # in brackets isn't compared.
  def self.check(platform:, version:)
    store = STORES[platform]
    return { update_required: false } unless store && older?(version, oldest(platform))

    { update_required: true, title: TITLE, line: LINE, **store.slice(:button_label, :store_url) }
  end

  def self.oldest(platform) = OldestAppVersion.find_by(platform: platform)&.version

  def self.older?(version, oldest)
    sent = read(version.is_a?(String) ? version[/\S+/] : nil)
    oldest = read(oldest)
    sent.present? && oldest.present? && sent < oldest
  end

  def self.read(name) = NAME.match?(name.to_s) ? Gem::Version.new(name) : nil

  # Staff set the oldest version allowed on a platform; an empty version allows every version again.
  # A version newer than every phone signed in is refused: nobody could get past the screen.
  def self.set(platform:, version:, by:)
    store = STORES[platform] or raise Admin::Refused, "Pick iPhone or Android."
    name = version.to_s.strip
    return OldestAppVersion.where(platform: platform).destroy_all if name.empty?
    raise Admin::Refused, "Type the version as numbers and dots, for example 2.1.0." unless NAME.match?(name) && name.length <= 40

    newest = in_use(platform).keys.max
    raise Admin::Refused, "No #{store[:phones]} are signed in to HiCoach yet, so there is no version to compare with." unless newest
    if read(name) > newest
      raise Admin::Refused, "No phone has HiCoach #{name} or newer yet, so all #{store[:phones]} would be locked out. The newest in use is #{newest}."
    end

    OldestAppVersion.find_or_initialize_by(platform: platform).update!(version: name, changed_by: by)
  end

  # The versions on the phones signed in now, each with its number of phones: { Gem::Version => 12 }.
  def self.in_use(platform)
    PushDevice.where(platform: platform).group(:app_version).count.each_with_object(Hash.new(0)) do |(name, phones), found|
      version = read(name[/\S+/])
      found[version] += phones if version
    end
  end
end
