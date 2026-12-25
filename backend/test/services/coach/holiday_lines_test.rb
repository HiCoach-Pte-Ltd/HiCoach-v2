require "test_helper"

# A holiday that touches many students: the page names five and opens the rest (Coach::HolidayLines.done's long).
class Coach::HolidayLinesTest < ActiveSupport::TestCase
  Paid = Struct.new(:back_minutes, :card_cents, :expired_minutes)
  CARD = Paid.new(0, 8_000, 0)
  CREDIT = Paid.new(60, 0, 0)

  NAMES = [ "Alex Tan", "Ben Koh", "Chloe", "Dan Lee", "Eve Lim", "Farah", "Gita Rao" ].freeze

  def done(names, classes: [])
    lessons = names.map { |name| [ name, name.split.first, t("2026-12-24 18:00"), name == "Chloe" ? CREDIT : CARD ] }
    Coach::HolidayLines.done(lessons: lessons, told: names, resumes: names.map { [ _1, Date.new(2026, 12, 31) ] }, classes: classes)
  end

  test "seven students: five are named, and every one is in the list that opens" do
    long = done(NAMES)[:long]
    assert_equal "Alex Tan, Ben Koh, Chloe, Dan Lee, Eve Lim and 2 more. Nobody is charged.", long.dig(:lessons, :short)
    assert_equal NAMES.map { "#{_1} on Thu 24 Dec" } + [ "Nobody is charged.", "Chloe has the credit back." ], long.dig(:lessons, :all)
    assert_equal({ short: "Alex Tan, Ben Koh, Chloe, Dan Lee, Eve Lim and 2 more have been told", all: NAMES }, long[:told])
    assert_equal "Alex Tan on Thu 31 Dec, Ben Koh on Thu 31 Dec, Chloe on Thu 31 Dec, Dan Lee on Thu 31 Dec, " \
                 "Eve Lim on Thu 31 Dec and 2 more.", long.dig(:resume, :short)
    assert_equal NAMES.map { "#{_1} on Thu 31 Dec" }, long.dig(:resume, :all)
  end

  test "a day is said once for two lessons on it" do
    assert_match(/\AAlex Tan on Thu 24 Dec\. /, done([ "Alex Tan", "Alex Tan" ])[:lines].sole)
  end

  test "a cancelled class is said whether the list is open or not" do
    long = done(NAMES, classes: [ [ "Clinic", t("2026-12-25 08:00"), 3 ] ])[:long]
    clinic = "Clinic on Fri 25 Dec is cancelled. Its students have been told, and nobody is charged."
    assert long.dig(:lessons, :short).end_with?("Nobody is charged. #{clinic}")
    assert_equal clinic, long.dig(:lessons, :all).last
  end

  test "six students or fewer are read as a sentence, and the sentences stay for the apps that know only them" do
    assert_nil done(NAMES.first(6))[:long]
    assert_equal "Alex Tan, Ben Koh, Chloe, Dan Lee, Eve Lim, Farah, and Gita Rao have been told", done(NAMES)[:told]
  end
end
