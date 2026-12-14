require "test_helper"

class Explore::AreasTest < ActiveSupport::TestCase
  test "the list is sorted, has one centre for each area and every centre is inside Singapore" do
    names = Explore::Areas::LIST.map(&:name)
    assert_equal names.sort, names
    assert_equal names.size, Explore::Areas::LIST.map(&:key).uniq.size
    Explore::Areas::LIST.each do |area|
      assert_includes 1.15..1.48, area.latitude, area.name
      assert_includes 103.6..104.05, area.longitude, area.name
    end
  end

  test "an area is found by its key in the address, and an unknown key is nil" do
    assert_equal "Ang Mo Kio", Explore::Areas.find("ang-mo-kio").name
    assert_nil Explore::Areas.find("atlantis")
    assert_nil Explore::Areas.find(nil)
  end

  test "the distance is a straight line in km" do
    tampines = Explore::Areas.find("tampines")
    assert_in_delta 0, Explore::Areas.km(tampines, tampines.latitude, tampines.longitude), 0.001
    # Tampines to Kallang Tennis Centre: 4.8 km north-south and 9.2 km east-west, so 10.3 km.
    assert_in_delta 10.3, Explore::Areas.km(tampines, 1.306412, 103.874508), 0.1
    # One degree of latitude is about 111 km.
    assert_in_delta 111.2, Explore::Areas.km(Explore::Areas::Area.new(key: "x", name: "X", latitude: 1.0, longitude: 103.8), 2.0, 103.8), 0.2
  end
end
