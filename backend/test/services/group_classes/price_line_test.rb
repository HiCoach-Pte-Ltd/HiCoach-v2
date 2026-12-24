require "test_helper"

# What each student pays by class size, in one sentence (GroupClasses::Price.line).
class GroupClasses::PriceLineTest < ActiveSupport::TestCase
  def line(*cents) = GroupClasses::Price.line(cents.each_with_index.map { |price, i| { students: i + 1, price_cents: price, price: Copy.money(price) } })

  test "sizes next to each other with one price are said once" do
    assert_equal "Each student pays S$60 with 1 in the class, S$50 with 2, or S$45 with 3 or 4.", line(6000, 5000, 4500, 4500)
    assert_equal "Each student pays S$60 with 1 in the class, or S$45 with 2 to 4.", line(6000, 4500, 4500, 4500)
    assert_equal "Each student pays S$60 with 1 or 2 in the class, or S$45 with 3.", line(6000, 6000, 4500)
  end

  test "with a price for each size, and with one price or many sizes, it reads as before" do
    assert_equal "Each student pays S$60 with 1 in the class, S$50 with 2 or S$55 with 3.", line(6000, 5000, 5500)
    assert_equal "Each student pays S$50 with 1 in the class, S$45 with 2 or S$50 with 3.", line(5000, 4500, 5000)
    assert_equal "Each student pays S$60.", line(6000, 6000)
    assert_equal "Each student pays S$40 to S$60, by how many are in the class.", line(6000, 5000, 4500, 4500, 4000)
  end
end
