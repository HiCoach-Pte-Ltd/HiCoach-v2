require "test_helper"
require "support/at_once"

# A parent takes a child off their list in the instant they book for that child in another window: the child was found,
# and is gone before the booking is saved (Children.kept). Tue 5 Jan 2027, 9:00 am.
class ChildRemovedWhileBookingTest < ActiveSupport::TestCase
  include AtOnce

  setup { @chloe = Children.add(@ann, name: "Chloe Tan", birth_year: 2018, now: now) }

  # The removal is done but not finished when the other starts, which finds the child and then waits for it.
  def as_the_child_goes(&other)
    @answers = Queue.new
    removed, go = Queue.new, gate
    removal = side do
      Learner.transaction do
        Children.remove(ann, Learner.find(@chloe.id))
        removed << true
        go.pop
      end
    end
    assert removed.pop(timeout: 15), "the child was never removed"
    booking = side(&other)
    wait_until("the other waits for the child") { waiting_for_a_row == 1 }
    go << true
    answers(removal, booking) - [ :done ]
  end

  def book(**more) = Requests::Book.new(ann, @mia, times: [ t("2027-01-07 10:00") ], now: now, **more).call
  def also_bens = GuardianLink.create!(parent: @ben, learner: @chloe)
  def nothing_made = assert_equal([ 0, 0, 0 ], [ Lesson.count, places.count, @bank.held.size ])

  test "booking for a child who is just removed: who it is for is asked again, and nothing is booked or held" do
    assert_equal [ "Pick who the lesson is for." ], as_the_child_goes { book(learner_id: @chloe.id) }
    nothing_made
  end

  test "Ben is her parent too: Ann, who has just left, pays for nothing" do
    also_bens
    assert_equal [ "Pick who the lesson is for." ], as_the_child_goes { book(learner_id: @chloe.id) }
    nothing_made
    assert_equal [ @ben.id ], @chloe.guardian_links.pluck(:parent_id)
  end

  test "the same when her name is given for a class: she would be a new child, whose birth year is asked" do
    also_bens
    clinic = group_class("2027-01-09 10:00", weekly: false)
    join = -> { GroupClasses::Join.new(GroupClass.find(clinic.id), ann, now: now, child_names: [ "Chloe Tan" ]).call }
    assert_equal [ Copy.child_birth_year("Chloe Tan") ], as_the_child_goes(&join)
    nothing_made
  end

  test "the booking is first: the child stays, as they have a lesson" do
    held, go = Queue.new, gate
    @answers = Queue.new
    booking = side do
      Learner.transaction do
        book(learner_id: @chloe.id)
        held << true
        go.pop
      end
    end
    assert held.pop(timeout: 15), "it was never booked"
    removal = side { Children.remove(ann, Learner.find(@chloe.id)) }
    wait_until("the removal waits for the child") { waiting_for_a_row == 1 }
    go << true
    assert_equal [ Copy.child_in_use("Chloe Tan") ], answers(booking, removal) - [ :done ]
    assert_equal @chloe.id, Lesson.sole.learner_id
  end
end
