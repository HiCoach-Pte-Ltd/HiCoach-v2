require "test_helper"

# What shows under a price as a coach types it (spec, "Showing the fee where a coach sets a price").
class Coach::PriceAdviceTest < ActiveSupport::TestCase
  def rate(cents, **options) = Coach::PriceAdvice.rate(cents, **options)

  test "an hourly rate: what a 1-hour lesson brings after the fee, and the rate to charge to receive the amount typed" do
    assert_equal({ receive_line: "For a 1-hour lesson you receive S$76.12 after HiCoach's S$3.88 fee (3.6% + S$1).",
                   advice_line: "To receive S$80, charge S$85.", suggested_cents: 8_500, use_label: "Use S$85" }, rate(8_000))
    assert_equal "To receive S$82.50, charge S$87.", rate(8_250)[:advice_line]
  end

  test "a group class rate is each student's payment" do
    assert_equal({ receive_line: "From each student in a 1-hour class you receive S$47.20 after HiCoach's S$2.80 fee (3.6% + S$1).",
                   advice_line: "To receive S$50 from each student, charge S$53.", suggested_cents: 5_300, use_label: "Use S$53" },
                 rate(5_000, per_student: true))
  end

  test "the lowest rate brings nothing, and says so" do
    assert_equal [ "For a 1-hour lesson you receive S$0 after HiCoach's S$1.04 fee (3.6% + S$1).", "To receive S$1.04, charge S$3." ],
                 rate(104).values_at(:receive_line, :advice_line)
  end

  test "no advice when the rate to charge would pass S$1,000" do
    assert_equal [ "To receive S$963, charge S$1,000.", 100_000 ], rate(96_300).values_at(:advice_line, :suggested_cents)
    assert_equal [ nil, nil, nil ], rate(96_400).values_at(:advice_line, :suggested_cents, :use_label)
    assert_equal "For a 1-hour lesson you receive S$963 after HiCoach's S$37 fee (3.6% + S$1).", rate(100_000)[:receive_line]
  end

  test "a rate the app wouldn't accept is refused" do
    [ 103, 100_001, nil, "8000", 80.5 ].each do |value|
      error = assert_raises(Requests::Refused) { rate(value) }
      assert_equal "invalid_rate", error.code, value.inspect
    end
  end

  test "a package: the price to charge for the whole package, or nothing past S$1,000 an hour" do
    assert_equal({ advice_line: "To receive S$750, charge S$784.", suggested_cents: 78_400, use_label: "Use S$784" },
                 Coach::PriceAdvice.package(75_000, 10))
    assert_equal({ advice_line: nil, suggested_cents: nil, use_label: nil }, Coach::PriceAdvice.package(990_000, 10))
  end
end
