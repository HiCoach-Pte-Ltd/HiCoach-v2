require "test_helper"

# Staff putting up and taking down Find a coach's banners (slice 11, piece 10; spec, "Find a coach, 14 Dec 2026",
# choice 13).
class BannersTest < ActiveSupport::TestCase
  PNG = "\x89PNG\r\n\x1A\n#{'x' * 100}".b
  JPEG = "\xFF\xD8\xFF\xE0#{'x' * 100}".b

  setup { @store = MediaStore.current = MediaStore::Fake.new }
  teardown { MediaStore.current = MediaStore::Fake.new }

  def put_up(image: PNG, alt_text: "20% off your first package", link: "", starts_on: "2026-12-20", ends_on: "2026-12-31")
    Banners.create!(image: StringIO.new(image), alt_text: alt_text, link: link, starts_on: starts_on, ends_on: ends_on,
                    staff: users(:lisa))
  end

  def refused(**args)
    assert_raises(Admin::Refused) { put_up(**args) }.message
  end

  test "a banner is saved with its image in the store, its type read from the file's first bytes" do
    banner = put_up(image: JPEG, alt_text: "  20% off   your first package ", link: "https://hicoach.app/explore?sport=tennis")

    assert_match %r{\Abanners/[0-9a-f-]{36}\.jpg\z}, banner.image_key
    assert_equal({ byte_size: JPEG.bytesize, content_type: "image/jpeg" }, @store.info(banner.image_key))
    assert_equal [ "20% off your first package", "/explore?sport=tennis", Date.new(2026, 12, 20), Date.new(2026, 12, 31) ],
                 [ banner.alt_text, banner.link_path, banner.starts_on, banner.ends_on ]
    assert_equal "image/png", @store.info(put_up.image_key)[:content_type]
  end

  test "the link is a page on hicoach.app, typed whole or as a path; any other address is refused" do
    assert_nil put_up(link: " ").link_path
    assert_equal "/", put_up(link: "https://hicoach.app").link_path
    assert_equal "/explore", put_up(link: "https://www.hicoach.app/explore").link_path
    assert_equal "/coach/ada-low", put_up(link: "/coach/ada-low").link_path

    [ "https://evil.example/explore", "https://hicoach.app.evil.example/", "http://hicoach.app/explore", "//evil.example",
      "javascript:alert(1)", "explore", "/explore page", "/\\evil.example" ].each do |link|
      assert_equal "The link must be a page on hicoach.app.", refused(link: link), link
    end
  end

  test "the image's words are required, and the image must be a JPEG or PNG of up to 5 MB" do
    assert_equal "Write what the image shows, for people who can't see it.", refused(alt_text: "  ")
    assert_equal "Keep what the image shows to 200 characters.", refused(alt_text: "a" * 201)
    assert_equal "The image must be a JPEG or PNG.", refused(image: "GIF89a#{'x' * 50}")
    assert_equal "The image is bigger than 5 MB.", refused(image: PNG + ("x" * 5.megabytes))
    assert_equal "Add the image.", assert_raises(Admin::Refused) {
      Banners.create!(image: nil, alt_text: "a", link: "", starts_on: "2026-12-20", ends_on: "2026-12-20", staff: nil)
    }.message
    assert_equal 0, Banner.count
  end

  test "both days are needed, and the last can't be before the first" do
    assert_equal "Pick the first day.", refused(starts_on: "")
    [ "31/12/2026", "9" * 200 ].each { |typed| assert_equal "Pick the last day.", refused(ends_on: typed) }
    assert_equal "The last day can't be before the first day.", refused(starts_on: "2026-12-21", ends_on: "2026-12-20")
    assert put_up(starts_on: "2026-12-20", ends_on: "2026-12-20"), "one day is fine"
  end

  test "with no store, or a store that can't be reached, nothing is saved" do
    MediaStore.current = nil
    assert_equal "Images can't be saved right now. Try again later.", refused

    store = MediaStore::Fake.new
    def store.write(*, **) = raise(MediaStore::Unavailable, "503")
    MediaStore.current = store
    assert_equal "Images can't be saved right now. Try again later.", refused
    assert_equal 0, Banner.count
  end

  test "taking a banner down deletes it and its image" do
    banner = put_up
    Banners.remove!(banner)
    assert_not Banner.exists?(banner.id)
    assert_nil @store.info(banner.image_key)
    assert_equal [ banner.image_key ], @store.deleted
  end
end
