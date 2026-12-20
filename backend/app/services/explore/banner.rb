module Explore
  # The banner at the top of Find a coach, on hicoach.app/explore and in the app (spec, "Find a coach, 14 Dec 2026",
  # choice 13): one at a time, the live one with the latest first day.
  module Banner
    Shown = Data.define(:image_url, :alt_text, :link_url)

    # Nil when none is live, or when its image can't be linked now.
    def self.call(now: Time.current)
      banner = live(now)
      image_url = banner && ::Coach::Media.link(banner.image_key)
      return unless image_url

      Shown.new(image_url: image_url, alt_text: banner.alt_text,
                link_url: banner.link_path && WebAddress.url(banner.link_path.delete_prefix("/")))
    end

    def self.live(now)
      ::Banner.live_on(now.in_time_zone("Asia/Singapore").to_date).order(starts_on: :desc, created_at: :desc).first
    end
  end
end
