# Where coaches' photos and showcase videos are kept (spec, "Coach set-up, 7 Dec 2026"): a private
# Cloud Storage bucket, read and written only through signed links, so the files never pass through
# the backend. MEDIA_BUCKET names the bucket and MEDIA_SIGNER the service account that signs the
# links (the one the backend runs as). Without a bucket, development and tests use MediaStore::Fake
# and production has no store (uploads answer media_unavailable).
#
# The pictures of coaches' IDs (Coach::IdPictures) are in a bucket of their own, ID_BUCKET, which keeps nothing that was
# deleted (deploy/live/setup.sh). Only the test site, where everybody is made up, puts them with the rest.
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
  # it was sent with: [where, bytes] pairs, any one of which will do. HEIC, MP4 and MOV are ISO media
  # files: a box size, then "ftyp" and the brand (an older MOV may open with another box).
  SIGNATURES = {
    "image/jpeg" => [ [ 0, "\xFF\xD8\xFF" ] ],
    "image/png" => [ [ 0, "\x89PNG\r\n\x1A\n" ] ],
    "application/pdf" => [ [ 0, "%PDF-" ] ],
    "image/heic" => %w[heic heix hevc hevx mif1 msf1].map { [ 4, "ftyp#{_1}" ] },
    "video/mp4" => [ [ 4, "ftyp" ] ],
    "video/quicktime" => %w[ftyp moov wide mdat free skip].map { [ 4, _1 ] }
  }.transform_values { |pairs| pairs.map { |at, bytes| [ at, bytes.b ].freeze }.freeze }.freeze
  # Enough of a file's start to tell its type.
  SIGNATURE_BYTES = 12

  # What an upload must send with its file: the type, the size range, and "only if nothing is there
  # yet" (generation 0), which makes an upload link good for one file.
  def self.upload_headers(content_type, max_bytes)
    { "Content-Type" => content_type, "x-goog-content-length-range" => "0,#{max_bytes}", "x-goog-if-generation-match" => "0" }
  end

  # Whether a file that begins with `start` is of `content_type`. False for a type not in SIGNATURES.
  def self.signed?(content_type, start)
    start = start.to_s.b
    SIGNATURES.fetch(content_type, []).any? { |at, bytes| start.byteslice(at, bytes.bytesize) == bytes }
  end

  # The start of a file of `content_type`, for tests and the fake store.
  def self.sample_start(content_type)
    at, bytes = SIGNATURES.fetch(content_type, [ [ 0, "".b ] ]).first
    ("\0".b * at) + bytes
  end

  def self.current
    return @current if defined?(@current)

    @current = build
  end

  # The store for the pictures of IDs. Nil on a live server without ID_BUCKET: they never go to the other bucket there.
  def self.for_ids
    bucket = ENV["ID_BUCKET"].presence
    return @for_ids ||= gcs(bucket) if bucket

    current if !Rails.env.production? || ENV["HICOACH_STAGING"] == "1"
  end

  class << self
    attr_writer :current
  end

  def self.build
    bucket = ENV["MEDIA_BUCKET"].presence
    return gcs(bucket) if bucket

    Rails.env.production? ? nil : Fake.new
  end

  def self.gcs(bucket) = Gcs.new(bucket: bucket, signer: ENV.fetch("MEDIA_SIGNER"))
  private_class_method :gcs
end
