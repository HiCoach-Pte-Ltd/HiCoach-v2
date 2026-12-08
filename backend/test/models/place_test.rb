require "test_helper"

class PlaceTest < ActiveSupport::TestCase
  def place(fetched_at, **attributes)
    Place.create!({ google_place_id: "ChIJ#{SecureRandom.hex(4)}", address: "52 Stadium Rd, Singapore",
                    latitude: 1.306412, longitude: 103.874508, position_fetched_at: fetched_at }.merge(attributes))
  end

  test "a position is good for 30 days from when it was fetched" do
    kallang = place(t("2026-12-01 09:00"))
    assert kallang.position?(t("2026-12-01 09:00"))
    assert kallang.position?(t("2026-12-31 08:59"))
    assert_not kallang.position?(t("2026-12-31 09:00"))
  end

  test "a place with nothing fetched has no position" do
    assert_not Place.new(google_place_id: "ChIJ1").position?
    assert_not place(nil).position?(t("2026-12-01 09:00"))
    assert_not place(t("2026-12-01 09:00"), longitude: nil).position?(t("2026-12-01 10:00"))
  end

  test "positions held for 30 days are cleared; the place and its address stay" do
    old = place(t("2026-11-11 09:00"))
    edge = place(t("2026-11-12 09:00"))
    fresh = place(t("2026-11-12 09:01"))
    never = place(nil, latitude: nil, longitude: nil)

    assert_equal 2, Place.clear_old_positions!(now: t("2026-12-12 09:00"))
    [ old, edge ].each do |cleared|
      cleared.reload
      assert_equal [ nil, nil, nil ], [ cleared.latitude, cleared.longitude, cleared.position_fetched_at ]
      assert_equal "52 Stadium Rd, Singapore", cleared.address
    end
    assert fresh.reload.position?(t("2026-12-12 09:00"))
    assert never.reload.persisted?
  end

  test "Google's id is needed, once, and must look like one" do
    assert_not Place.new.valid?
    assert_not Place.new(google_place_id: "has spaces/and a slash").valid?
    place(nil, google_place_id: "ChIJsame")
    assert_not Place.new(google_place_id: "ChIJsame").valid?
    assert_raises(ActiveRecord::RecordNotUnique) { Place.new(google_place_id: "ChIJsame").save!(validate: false) }
  end
end
