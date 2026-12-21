require "test_helper"

# MediaStore.signed?: a file is known by its first bytes, not by the type it was sent as.
class MediaStoreTest < ActiveSupport::TestCase
  test "each type is known by its start" do
    {
      "image/jpeg" => "\xFF\xD8\xFF\xE0\x00\x10JFIF".b,
      "image/png" => "\x89PNG\r\n\x1A\n\x00\x00".b,
      "application/pdf" => "%PDF-1.7\n".b,
      "image/heic" => "\x00\x00\x00\x18ftypheic".b,
      "video/mp4" => "\x00\x00\x00\x20ftypisom".b,
      "video/quicktime" => "\x00\x00\x00\x14ftypqt  ".b
    }.each { |type, start| assert MediaStore.signed?(type, start), type }
    assert MediaStore.signed?("video/quicktime", "\x00\x00\x00\x08wide".b)
  end

  test "a start of another type, a short or missing start, or a type HiCoach doesn't take is refused" do
    assert_not MediaStore.signed?("image/jpeg", "\x89PNG\r\n\x1A\n".b)
    assert_not MediaStore.signed?("image/heic", "\x00\x00\x00\x20ftypisom".b)
    assert_not MediaStore.signed?("video/mp4", "<html><body>")
    assert_not MediaStore.signed?("image/png", "\x89P".b)
    assert_not MediaStore.signed?("application/pdf", nil)
    assert_not MediaStore.signed?("text/html", "<html>")
  end

  test "each type's sample start passes its own check" do
    MediaStore::SIGNATURES.each_key { |type| assert MediaStore.signed?(type, MediaStore.sample_start(type)), type }
  end
end
