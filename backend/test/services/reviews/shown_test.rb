require "test_helper"
require Rails.root.join("test/support/review_world")

# A review as other people see it (spec, "Find a coach, 14 Dec 2026"): the author's first name and the first
# letter of the last name, the stars, the words and the day it was last changed; the last changed first.
class Reviews::ShownTest < ActiveSupport::TestCase
  include ReviewWorld

  NOW = ActiveSupport::TimeZone["Asia/Singapore"].parse("2026-12-14 10:00")

  setup { travel_to NOW }

  def daniel = coach_profiles(:daniel)
  def list(limit: 5, offset: 0) = Reviews::Shown.list(daniel, now: Time.current, limit: limit, offset: offset)

  test "Lisa's review shows as Lisa M., with the stars, the words and the day, and nothing more of her" do
    review = Review.create!(coach_profile: daniel, author: users(:lisa), stars: 4, words: "Patient with Chloe.")
    item = list.sole
    assert_equal [ review.id, "Lisa M.", 4, "4 out of 5 stars", "Patient with Chloe.", "Mon 14 Dec" ],
                 item.to_h.values_at(:id, :author, :stars, :stars_spoken, :words, :changed)
    assert_no_match(/Moh|Chloe Moh|@|photo/, item.to_h.except(:words).to_s)
  end

  test "an anonymous review shows as A student, with nothing of its author, also once they close their account" do
    lisa = users(:lisa)
    Review.create!(coach_profile: daniel, author: lisa, stars: 4, words: "Clear drills.", anonymous: true)
    2.times do
      assert_equal [ "A student", 4, "Clear drills." ], list.sole.to_h.values_at(:author, :stars, :words)
      assert_no_match(/Lisa|Moh|#{lisa.id}|anonymous/i, list.sole.to_h.to_json)
      lisa.update_columns(closed_at: Time.current)
    end
  end

  test "a name of one word stays as it is, and of three words is the first and the last's letter" do
    assert_equal [ "Lisa M.", "Mary T.", "Priya", "" ], [ "Lisa Moh", "Mary Ann Tan", " Priya ", "" ].map { Reviews::Shown.author(_1) }
    # A Tamil letter keeps its vowel sign.
    assert_equal "கார்த்திகேயன் சு.", Reviews::Shown.author("கார்த்திகேயன் சுப்பிரமணியம்")
  end

  test "one word that isn't only letters, as the start of an email can be, is its first letter" do
    names = [ "ana.lim1990", "j_tan", "Mary-Jo", "O'Neil", "Zoë", "2024" ]
    assert_equal [ "A.", "J.", "Mary-Jo", "O'Neil", "Zoë", "2." ], names.map { Reviews::Shown.author(_1) }
  end

  test "the last word's letter is taken from the last word with a letter in it" do
    names = [ "Lisa Moh (mum)", "Lisa Moh Jr.", "Lisa (Moh)", "Lisa Moh 2", "Lisa 2" ]
    assert_equal [ "Lisa M.", "Lisa J.", "Lisa M.", "Lisa M.", "Lisa" ], names.map { Reviews::Shown.author(_1) }
  end

  test "the last changed first, the year said for another year's, and no words is nil" do
    old = make_review(daniel, name: "Ben Ong", stars: 3, at: t("2025-11-02 09:00"))
    new = make_review(daniel, name: "Cara Wee", stars: 5, words: "Great.", at: t("2026-12-12 09:00"))
    assert_equal [ [ new.id, "Sat 12 Dec", "Great." ], [ old.id, "Sun 2 Nov 2025", nil ] ], list.map { _1.to_h.values_at(:id, :changed, :words) }
  end

  test "a hidden review and a switched-off author's don't show" do
    make_review(daniel, name: "Ben Ong")
    make_review(daniel, name: "Cara Wee").update!(hidden_at: Time.current, hidden_by: users(:marcus), hidden_reason: "Abuse")
    make_review(daniel, name: "Dev Rao").author.update_columns(switched_off_at: Time.current)
    assert_equal [ "Ben O." ], list.map(&:author)
  end

  test "limit and offset page through the list" do
    reviews = (1..7).map { |n| make_review(daniel, at: NOW - n.hours) }
    assert_equal reviews.first(5).map(&:id), list.map(&:id)
    assert_equal reviews.last(2).map(&:id), list(offset: 5).map(&:id)
  end
end
