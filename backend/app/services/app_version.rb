# The app's "Update required" screen (spec, "The app", "Update required"): whether a phone's HiCoach is
# older than the oldest version HiCoach still supports, and the words and store link the screen shows.
# The server decides and the app shows the answer. Whatever can't be read (the version, the platform) asks
# for no update, so a mistake never locks anyone out. Staff set the oldest version in the admin panel.
# The same answer carries the line on top of the app's screens, when staff wrote one (AppNotice).
module AppVersion
  TITLE = "Update HiCoach".freeze
  # The second part is for a phone too old for the newer app: v2 needs Android 7 or iOS 15.
  LINE = "This version of HiCoach is no longer supported. Update to keep using it.\n\n" \
         "Can't update this phone? Students and parents can open hicoach.app in its browser. " \
         "Coaches can open coach.hicoach.app on a newer phone or a computer.".freeze
  # The store links are the live listings, the ones hicoach.app offers (Student::AppOffer).
  STORES = {
    "ios" => { phones: "iPhones", store: "the App Store", button_label: "Update on the App Store", store_url: Student::AppOffer::APP_STORE_URL },
    "android" => { phones: "Android phones", store: "Google Play", button_label: "Update on Google Play", store_url: Student::AppOffer::PLAY_URL }
  }.freeze
  # A version name as the stores take it: numbers and dots ("2.1.0").
  NAME = /\A\d+(\.\d+)*\z/
  # As long as a small phone with large text can hold.
  NOTICE_MAX = 140

  # platform: "ios" or "android". version: "1.4.0" or "1.4.0 (57)", as the app writes it; the build number
  # in brackets isn't compared.
  def self.check(platform:, version:)
    store = STORES[platform]
    return { update_required: false, notice: notice(platform, version) }.compact unless store && older?(version, oldest(platform))

    { update_required: true, title: TITLE, line: LINE, **store.slice(:button_label, :store_url) }
  end

  # The words of the line for this version of the app, or nil. A line for some versions leaves out an app whose
  # version can't be read.
  def self.notice(platform, version)
    notice = AppNotice.find_by(platform: platform) or return
    return notice.words unless notice.to_version

    sent = read(version.is_a?(String) ? version[/\S+/] : nil)
    notice.words if sent && sent <= read(notice.to_version)
  end

  # Staff write the line for one kind of phone. It takes the place of the one before.
  def self.write_notice(platform:, words:, to_version:, by:)
    raise Admin::Refused, "Pick iPhone or Android." unless STORES.key?(platform)
    words = words.to_s.squish
    raise Admin::Refused.new("Write the line first.", field: :words) if words.empty?
    raise Admin::Refused.new("Keep the line to #{NOTICE_MAX} characters. It has #{words.length}.", field: :words) if words.length > NOTICE_MAX

    AppNotice.find_or_initialize_by(platform: platform)
             .update!(words: words, to_version: typed(to_version, field: :to_version).presence, written_by: by)
  end

  # A version name as staff typed it, or "" for none.
  def self.typed(version, field: :version)
    name = version.to_s.strip
    return name if name.empty? || (NAME.match?(name) && name.length <= 40)

    raise Admin::Refused.new("Type the version as numbers and dots, for example 2.1.0.", field: field)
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
    name = typed(version)
    return OldestAppVersion.where(platform: platform).destroy_all if name.empty?

    newest = in_use(platform).keys.max
    raise Admin::Refused.new("No #{store[:phones]} are signed in to HiCoach yet, so there is no version to compare with.", field: :version) unless newest
    if read(name) > newest
      raise Admin::Refused.new("No phone has HiCoach #{name} or newer yet, so all #{store[:phones]} would be locked out. " \
                               "The newest in use is #{newest}.", field: :version)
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
