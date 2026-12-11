# A booking, or a weekly request, that can ask for a group class instead of a lesson (spec, "A student
# starts a class", Joshua, 8 and 11 Dec 2026). class_rates are the coach's rates by class size when it
# was asked for, {"1" => 8000, "2" => 6000}, up to the size the student chose; empty for a lesson. Once
# the coach accepts, the request is "class_made" and the class is its own (GroupClasses::FromRequest).
#
# What the class would cost is read as a class's own price is (GroupClasses::Price).
module AsksForClass
  extend ActiveSupport::Concern

  def for_class? = class_rates.any?
  def rate_card = GroupClasses::Rates.new(class_rates)
  # The most students the class would take. One is enough for it to go ahead.
  def capacity = rate_card.largest
  def min_students = 1
end
