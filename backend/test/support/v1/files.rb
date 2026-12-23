# The made-up files of the made-up v1: rows in Active Storage's two tables, and the files themselves, which a test puts
# in a folder (V1Files.folder). Nobody is in these pictures: they are plain colours.
module V1Files
  # A plain PNG, red on its left half and blue on its right. Written by hand, because the image library must not be used
  # before the test processes are split: its threads don't survive that.
  def self.picture(width, height)
    row = "\0".b + ([ 220, 20, 20 ].pack("C3") * (width / 2)) + ([ 20, 20, 220 ].pack("C3") * (width - (width / 2)))
    chunk = ->(type, data) { [ data.bytesize ].pack("N") + type.b + data + [ Zlib.crc32(type.b + data) ].pack("N") }
    "\x89PNG\r\n\x1A\n".b + chunk.call("IHDR", [ width, height, 8, 2, 0, 0, 0 ].pack("NNC5")) +
      chunk.call("IDAT", Zlib::Deflate.deflate(row * height)) + chunk.call("IEND", "".b)
  end

  # name => the file's bytes. Not real videos: only how they begin is read.
  ALL = {
    daniel_new: picture(2000, 1500), daniel_old: picture(300, 300), daniel_robot: picture(50, 50),
    daniel_intro: "\0\0\0\x18ftypmp42".b + ("v" * 500), daniel_showcase: "\0\0\0\x18ftypmp42".b + ("s" * 500),
    maya: picture(400, 600), maya_intro: "\0\0\0\x14ftypqt  ".b + ("m" * 500),
    priya: picture(500, 500), priya_intro: "\0\0\0\x18ftypmp42".b + ("p" * 100),
    ben: "GIF89a".b + ("g" * 100), ben_intro: "\0\0\0\x18ftypmp42".b + ("b" * 100),
    lisa: picture(500, 500), tom: picture(500, 500)
  }.freeze

  def self.key(name) = "v1key#{name.to_s.delete('_')}"

  # A folder with every file but those in `without`; `with` puts other bytes in place of a file's own.
  def self.folder(without: [], with: {})
    Dir.mktmpdir do |dir|
      ALL.merge(with).except(*without).each { |name, bytes| File.binwrite(File.join(dir, key(name)), bytes) }
      yield dir
    end
  end
end

module V1Database
  file = lambda do |name, record_type, record, attached_as, content_type, day: 1, metadata: '{"identified":true}'|
    bytes = V1Files::ALL.fetch(name)
    at = Time.utc(2025, 7, day)
    add "active_storage_blobs", [ { id: id("blob-#{name}"), key: V1Files.key(name), filename: "#{name}.bin", content_type:, metadata:, service_name: "amazon",
                                    byte_size: bytes.bytesize, checksum: Digest::MD5.base64digest(bytes), created_at: at } ]
    add "active_storage_attachments", [ { id: id("attachment-#{name}"), name: attached_as, record_type:, record_id: id(record), blob_id: id("blob-#{name}"), created_at: at } ]
  end

  file.call(:daniel_old, "User", :daniel, "avatar", "image/png")
  file.call(:daniel_new, "User", :daniel, "avatar", "image/png", day: 9)
  file.call(:daniel_robot, "User", :daniel, "avatar", "image/png", day: 20, metadata: '{"source":"robohash"}')
  file.call(:daniel_intro, "Coach", "coach-daniel", "intro", "video/mp4")
  file.call(:daniel_showcase, "Coach", "coach-daniel", "student_showcase", "video/mp4")
  file.call(:maya, "User", :maya, "avatar", "image/png")
  file.call(:maya_intro, "Coach", "coach-maya", "intro", "video/quicktime")
  file.call(:priya, "User", :in_v2_already, "avatar", "image/png")
  file.call(:priya_intro, "Coach", "coach-priya", "intro", "video/mp4")
  # A GIF, which the coach app doesn't take.
  file.call(:ben, "User", :ben, "avatar", "image/gif")
  file.call(:ben_intro, "Coach", "coach-ben", "intro", "video/mp4")
  # A student, and a coach whose row was deleted in v1.
  file.call(:lisa, "User", :lisa, "avatar", "image/png")
  file.call(:tom, "User", :tom, "avatar", "image/png")
end
