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

    # A link that shows the file, or nil when the store can't sign one now.
    def self.link(key)
      store = MediaStore.current
      return unless key && store

      Rails.cache.fetch([ "media-link", key ], expires_in: READ_LINK_REUSED) { store.read_url(key, expires_in: READ_LINK) }
    rescue MediaStore::Unavailable => e
      Rails.error.report(e, handled: true)
      nil
    end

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

    # Takes the photo or video down. Returns call.
    def remove!(kind)
      spec_for(kind)
      replace(kind, nil)
      call
    end

    private

    def replace(kind, key)
      column = :"#{kind}_key"
      old = nil
      CoachLock.with(@coach) do
        @coach.reload
        old = @coach[column]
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
