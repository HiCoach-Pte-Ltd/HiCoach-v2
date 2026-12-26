require "test_helper"
require_relative "admin_test_helper"

# The admin panel's Banners page (slice 11, piece 10; spec, "Find a coach, 14 Dec 2026", choice 13).
class AdminBannersTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  PNG = "\x89PNG\r\n\x1A\n#{'x' * 100}".b

  setup do
    @store = MediaStore.current = MediaStore::Fake.new
    travel_to(t("2026-12-20 10:00"))
    @sam = sign_in_staff
  end
  teardown { MediaStore.current = MediaStore::Fake.new }

  def image = Rack::Test::UploadedFile.new(StringIO.new(PNG), "image/png", original_filename: "banner.png")

  test "staff put up a banner, see whether it shows, and take it down" do
    post "/admin/banners", params: { image: image, alt_text: "20% off your first package", link: "https://hicoach.app/explore",
                                     starts_on: "2026-12-20", ends_on: "2026-12-31" }
    assert_redirected_to "/admin/banners"
    assert_equal "The banner is saved.", flash[:notice]
    banner = Banner.sole
    assert_equal @sam, banner.created_by

    post "/admin/banners", params: { image: image, alt_text: "Later", starts_on: "2026-12-24", ends_on: "2026-12-26" }
    get "/admin/banners"
    assert_response :ok
    assert_select "h2", "Showing or to come"
    assert_select "tr", text: /20% off your first package.*hicoach\.app\/explore.*Showing now/m
    assert_select "tr", text: /Later.*From Thu 24 Dec 2026/m
    assert_select "nav a.is-current", "Banners"
    assert_equal "Take this banner down and delete its image?\n\n20% off your first package\n\nIt can't be undone.",
                 css_select("form[action='/admin/banners/#{banner.id}']").sole["data-ask"]

    delete "/admin/banners/#{banner.id}"
    assert_equal "The banner is taken down.", flash[:notice]
    assert_equal [ "Later" ], Banner.pluck(:alt_text)
    assert_includes @store.deleted, banner.image_key
  end

  test "a refused banner says why and saves nothing" do
    get "/admin/banners"
    assert_select "input[name=starts_on][value='2026-12-20']", 1, "today, until staff pick another day"
    post "/admin/banners", params: { image: image, alt_text: "Hi", link: "https://evil.example", starts_on: "2026-12-20", ends_on: "2026-12-31" }
    assert_equal "The link must be a page on hicoach.app.", flash[:alert]
    assert_select "input[name=link][value='https://evil.example']"
    post "/admin/banners", params: { alt_text: "Hi", starts_on: "2026-12-20", ends_on: "2026-12-31" }
    assert_equal "Add the image.", flash[:alert]
    assert_response :unprocessable_entity
    { alt_text: "Hi", starts_on: "2026-12-20", ends_on: "2026-12-31" }.each { |name, value| assert_select "input[name=#{name}][value='#{value}']" }
    assert_equal 0, Banner.count
  end

  test "of two banners for one day the one with the later first day shows, stands first, and the other says why it doesn't" do
    { "Older" => 10, "Newer" => 15 }.each { |words, day| Banner.create!(image_key: "banners/#{day}.png", alt_text: words, starts_on: Date.new(2026, 12, day), ends_on: Date.new(2026, 12, 31)) }
    get "/admin/banners"
    assert_equal [ [ "Newer", "Showing now" ], [ "Older", "Not shown: a banner with a later first day is showing" ] ],
                 css_select("[aria-label='Showing or to come'] tbody tr").map { |row| [ 2, 5 ].map { row.at_css("td:nth-child(#{_1})").text } }
  end

  test "a past banner is listed apart, as ended" do
    Banner.create!(image_key: "banners/old.png", alt_text: "November", starts_on: Date.new(2026, 11, 1), ends_on: Date.new(2026, 11, 30))
    get "/admin/banners"
    assert_select ".admin-empty", "No banner is up. Find a coach shows none."
    assert_select "tr", text: /November.*Ended/m
    assert_select "tr button", "Delete"
    delete "/admin/banners/#{Banner.sole.id}"
    assert_equal "The banner is deleted.", flash[:notice]
    assert_equal 'Deleted the past banner "November"', StaffAction.last.words
  end
end
