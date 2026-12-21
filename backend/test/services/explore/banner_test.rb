require "test_helper"

# The banner at the top of Find a coach (slice 11, piece 10; spec, "Find a coach, 14 Dec 2026", choice 13): one at a
# time, the live one with the latest first day.
class ExploreBannerTest < ActiveSupport::TestCase
  def banner(first, last, alt: "A banner", link_path: nil)
    Banner.create!(image_key: "banners/#{SecureRandom.uuid}.png", alt_text: alt, link_path: link_path,
                   starts_on: Date.iso8601(first), ends_on: Date.iso8601(last))
  end

  test "only a banner inside its days shows, by the Singapore date" do
    banner("2026-12-20", "2026-12-21", alt: "December", link_path: "/explore?sport=tennis")

    assert_nil Explore::Banner.call(now: t("2026-12-19 23:59"))
    shown = Explore::Banner.call(now: t("2026-12-20 00:00"))
    assert_equal "December", shown.alt_text
    assert_equal "#{WebAddress.base}/explore?sport=tennis", shown.link_url
    assert_match %r{/banners/.+\.png}, shown.image_url
    assert Explore::Banner.call(now: t("2026-12-21 23:59")), "the last day counts"
    assert_nil Explore::Banner.call(now: t("2026-12-22 00:00"))
    assert_nil Explore::Banner.call(now: Time.utc(2026, 12, 19, 15, 59)), "11:59 pm on the 19th in Singapore"
  end

  test "of two live banners, the one with the later first day shows; with none linked, no link" do
    banner("2026-12-01", "2026-12-31", alt: "All month")
    banner("2026-12-20", "2026-12-25", alt: "Christmas")

    assert_equal "All month", Explore::Banner.call(now: t("2026-12-19 12:00")).alt_text
    shown = Explore::Banner.call(now: t("2026-12-24 12:00"))
    assert_equal [ "Christmas", nil ], [ shown.alt_text, shown.link_url ]
    assert_equal "All month", Explore::Banner.call(now: t("2026-12-26 12:00")).alt_text
  end

  test "no banner while the image can't be linked" do
    banner("2026-12-20", "2026-12-21")
    MediaStore.current = nil
    assert_nil Explore::Banner.call(now: t("2026-12-20 12:00"))
  ensure
    MediaStore.current = MediaStore::Fake.new
  end
end
