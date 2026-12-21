# Where coaches' photos and showcase videos are kept (spec, "Coach set-up, 7 Dec 2026"): a private
# Cloud Storage bucket, read and written only through signed links, so the files never pass through
# the backend. MEDIA_BUCKET names the bucket and MEDIA_SIGNER the service account that signs the
# links (the one the backend runs as). Without a bucket, development and tests use MediaStore::Fake
# and production has no store (uploads answer media_unavailable).
#
# A store answers:
#   upload(key, content_type:, max_bytes:, expires_in:) -> { url:, headers: } for one PUT
#   read_url(key, expires_in:) -> a link that shows the file
#   write(key, data, content_type:) saves a file the backend holds (a banner staff upload)
#   info(key) -> { byte_size:, content_type: }, or nil when there is no such file
#   start(key, length) -> the file's first `length` bytes, or nil when there is no such file
#   delete(key)
module MediaStore
  # The bucket couldn't be reached, or refused.
  class Unavailable < StandardError; end

  # How each type of file HiCoach takes begins, so a file is known by what it holds, not by the type
  # it was sent with.
  SIGNATURES = { "image/jpeg" => "\xFF\xD8\xFF".b, "image/png" => "\x89PNG\r\n\x1A\n".b, "application/pdf" => "%PDF-".b }.freeze

  def self.current
    return @current if defined?(@current)

    @current = build
  end

  class << self
    attr_writer :current
  end

  def self.build
    bucket = ENV["MEDIA_BUCKET"].presence
    return Gcs.new(bucket: bucket, signer: ENV.fetch("MEDIA_SIGNER")) if bucket

    Rails.env.production? ? nil : Fake.new
  end
end
