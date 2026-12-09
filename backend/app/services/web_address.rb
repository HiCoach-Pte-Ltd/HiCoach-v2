# Addresses on the student's side of HiCoach: lesson links and booking pages. WEB_BASE_URL is
# https://hicoach.app once v2 is live; until then the test backend's own address (spec, "Lesson links and
# Invite: answers of 7 Dec 2026"). Without it set, hicoach.app.
module WebAddress
  DEFAULT = "https://hicoach.app".freeze

  def self.base
    ENV.fetch("WEB_BASE_URL", "").strip.delete_suffix("/").presence || DEFAULT
  end

  def self.url(path)
    "#{base}/#{path}"
  end

  # A page of the website itself (terms, privacy, support): always hicoach.app, also from the test backend.
  def self.site(page)
    "#{DEFAULT}/#{page}"
  end

  # "hicoach.app/l/K7QM4-XP2RD": an address as shown in messages, without https://.
  def self.shown(url)
    url.delete_prefix("https://").delete_prefix("http://")
  end
end
