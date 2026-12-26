module Coach
  # The coach's photo and showcase video (spec, "Coach set-up, 7 Dec 2026"). The app asks for an
  # upload link (start_upload!), sends the file straight to the bucket (MediaStore), then attaches it
  # (attach!): the backend checks the file is there, of an allowed type and size, and it shows at once.
  # A new photo or video replaces the old one, which is deleted. Files are shown through signed links
  # (link). The app crops the photo square and keeps the video to 60 seconds before uploading; the
  # backend can't measure a video's length.
  class Media
    KINDS = {
      "photo" => { types: { "image/jpeg" => "jpg", "image/png" => "png", "image/heic" => "heic" }, max_bytes: 10.megabytes },
      "video" => { types: { "video/mp4" => "mp4", "video/quicktime" => "mov" }, max_bytes: 100.megabytes }
    }.freeze
    UPLOAD_LINK = 15.minutes
    # A signed link works for 6 hours and is reused for 5, so a screen open a while keeps working.
    READ_LINK = 6.hours
    READ_LINK_REUSED = 5.hours

    # While links can't be signed, one page a minute tries: a page shows many photos, and would wait for each.
    LINKS_DOWN = "media-links-down".freeze
    # How many links are signed side by side.
    AT_ONCE = 20

    # A link that shows the file, or nil when the store can't sign one now.
    def self.link(key)
      store = MediaStore.current
      return unless key && store

      Rails.cache.fetch(link_name(key), expires_in: READ_LINK_REUSED) do
        return if Rails.cache.exist?(LINKS_DOWN)

        store.read_url(key, expires_in: READ_LINK).tap { Outage.over("pictures") }
      end
    rescue MediaStore::Unavailable => e
      links_down(e)
    end

    # For a page with many photos, before it asks link for each: the links not kept yet are signed side by side, as
    # Google is asked once for every one. Only the store is used in the threads, never the database.
    def self.ready(keys)
      store = MediaStore.current
      names = keys.compact.uniq.to_h { [ link_name(_1), _1 ] }
      return unless store && names.any?

      missing = names.except(*Rails.cache.read_multi(*names.keys).keys)
      return if missing.empty? || Rails.cache.exist?(LINKS_DOWN)

      signed = missing.each_slice(AT_ONCE).flat_map do |slice|
        slice.map { |name, key| [ name, Thread.new { signed_or_error(store, key) } ] }.map { |name, thread| [ name, thread.value ] }
      end
      failed, links = signed.partition { |_, link| link.is_a?(MediaStore::Unavailable) }
      Rails.cache.write_multi(links.to_h, expires_in: READ_LINK_REUSED)
      failed.any? ? links_down(failed.first.last) : Outage.over("pictures")
    end

    def self.signed_or_error(store, key)
      store.read_url(key, expires_in: READ_LINK)
    rescue MediaStore::Unavailable => e
      e
    end

    def self.link_name(key) = [ "media-link", key ]

    def self.links_down(error)
      Rails.cache.write(LINKS_DOWN, true, expires_in: 1.minute)
      Outage.failed("pictures", error, after: 10.minutes, what_it_means: "Coaches' photos don't show: Google's storage doesn't answer")
      nil
    end
    private_class_method :link_name, :links_down, :signed_or_error

    def initialize(coach_profile, store: MediaStore.current)
      @coach = coach_profile
      @store = store
    end

    # { photo: { url } or nil, video: { url, content_type } or nil, limits: [...] }
    def call
      photo = @coach.photo_link
      { photo: photo && { url: photo },
        video: @coach.video_key && { url: self.class.link(@coach.video_key), content_type: content_type(@coach.video_key) },
        limits: KINDS.map { |kind, spec| { kind: kind, content_types: spec[:types].keys, max_bytes: spec[:max_bytes] } } }
    end

    # kind: "photo" or "video". Answers where to send the file: { key, upload_url, headers, expires_at }.
    def start_upload!(kind, content_type, byte_size)
      spec = spec_for(kind)
      extension = spec[:types][content_type.to_s] || refuse("media_type", Copy.media_type(kind))
      size = byte_size.is_a?(Integer) ? byte_size : Integer(byte_size.to_s, 10, exception: false)
      refuse("media_size", Copy.media_size(kind, spec[:max_bytes])) unless size&.positive? && size <= spec[:max_bytes]

      key = "coaches/#{@coach.id}/#{kind}/#{SecureRandom.uuid}.#{extension}"
      upload = store!.upload(key, content_type: content_type.to_s, max_bytes: spec[:max_bytes], expires_in: UPLOAD_LINK)
      { key: key, upload_url: upload[:url], headers: upload[:headers], expires_at: (Time.current + UPLOAD_LINK).iso8601 }
    end

    # Shows the uploaded file as the coach's photo or video. Returns call.
    def attach!(kind, key)
      spec = spec_for(kind)
      key = key.to_s
      refuse("media_missing") unless key.start_with?("coaches/#{@coach.id}/#{kind}/")
      info = store!.info(key) || refuse("media_missing")
      unless spec[:types].key?(info[:content_type]) && info[:byte_size] <= spec[:max_bytes] &&
             MediaStore.signed?(info[:content_type], @store.start(key, MediaStore::SIGNATURE_BYTES))
        @store.delete(key)
        refuse("media_type", Copy.media_type(kind))
      end

      replace(kind, key)
      call
    end

    # Takes the photo or video down. Returns call. seen: the file staff looked at; one the coach put in its place since
    # stays (nil: whichever is there).
    def remove!(kind, seen: nil)
      spec_for(kind)
      replace(kind, nil, seen: seen)
      call
    end

    private

    def replace(kind, key, seen: nil)
      column = :"#{kind}_key"
      old = nil
      CoachLock.with(@coach) do
        @coach.reload
        old = @coach[column]
        refuse("media_changed", "#{Copy.changed_since('the coach')} Look at the #{kind} below first.") if seen && old && old != seen

        @coach.update!(column => key)
      end
      discard(old) if old && old != key
    end

    # The old file is no longer shown; if the bucket can't delete it now, it is only left behind.
    def discard(key)
      store!.delete(key)
    rescue MediaStore::Unavailable => e
      Rails.error.report(e, handled: true)
    end

    def content_type(key)
      KINDS.fetch("video")[:types].key(File.extname(key).delete_prefix("."))
    end

    def spec_for(kind)
      KINDS[kind.to_s] || refuse("media_kind")
    end

    def store!
      @store || raise(::Requests::Refused.new("media_unavailable", Copy.refusal("media_unavailable")))
    end

    def refuse(code, message = Copy.refusal(code))
      raise ::Requests::Refused.new(code, message)
    end
  end
end
