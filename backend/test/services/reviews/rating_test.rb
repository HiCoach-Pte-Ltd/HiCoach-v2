require "test_helper"
require Rails.root.join("test/support/review_world")

# A coach's rating: the average of the reviews that show, to one decimal, and how many (spec, "Find a coach,
# 14 Dec 2026").
class Reviews::RatingTest < ActiveSupport::TestCase
  include ReviewWorld

  def daniel = coach_profiles(:daniel)
  def mei = coach_profiles(:mei)
  def rating(coach = daniel) = Reviews::Rating.for(coach)

  test "the average to one decimal, how many, and the words for the card and a screen reader" do
    make_review(daniel, stars: 5)
    make_review(daniel, stars: 5)
    make_review(daniel, stars: 4)
    make_review(daniel, stars: 5)
    # 19 / 4 = 4.75, which reads 4.8.
    assert_equal [ "4.8", 4, "4.8 (4 reviews)", "Rated 4.8 out of 5 from 4 reviews" ],
                 [ rating.average_text, rating.count, rating.line, rating.spoken ]
  end

  test "one review says one review, and a whole number keeps its decimal" do
    make_review(daniel, stars: 5)
    assert_equal [ "5.0 (1 review)", "Rated 5.0 out of 5 from 1 review" ], [ rating.line, rating.spoken ]
  end

  test "with none: No reviews yet, no average" do
    assert_equal [ nil, nil, 0, "No reviews yet", "No reviews yet" ],
                 [ rating.average, rating.average_text, rating.count, rating.line, rating.spoken ]
  end

  test "a hidden review and the reviews of a switched-off author don't count" do
    make_review(daniel, stars: 5)
    make_review(daniel, stars: 1).update!(hidden_at: Time.current, hidden_by: users(:marcus), hidden_reason: "Abuse")
    make_review(daniel, stars: 1).author.update_columns(switched_off_at: Time.current)
    assert_equal "5.0 (1 review)", rating.line
  end

  test "another coach's reviews count for that coach only" do
    make_review(daniel, stars: 4)
    make_review(mei, stars: 2)
    assert_equal [ "4.0 (1 review)", "2.0 (1 review)" ], [ rating.line, rating(mei).line ]
  end

  test "a page of coaches is read in one query, however many coaches and reviews" do
    coaches = [ daniel, mei, coach_profiles(:new_coach) ]
    coaches.each { |coach| 3.times { make_review(coach, stars: 4) } }
    ratings = nil
    count = 0
    counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { ratings = Reviews::Rating.many(coaches.map(&:id)) }
    assert_equal 1, count
    assert_equal coaches.map(&:id), ratings.keys
    assert_equal [ 3, 3, 3 ], ratings.values.map(&:count)
  end
end
