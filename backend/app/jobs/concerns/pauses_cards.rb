# A job that holds or charges cards for what is booked: while staff have stopped that (Paused) it does nothing but let go
# the holds nobody needs any more (let_go), as people can still cancel. It looks for whatever is due each time it runs,
# so the first run afterwards takes up what waited.
#
# Included before KeepsFailures: a run that is stopped here then keeps nothing for the panel's "Timed work" page. The lessons
# that failed before it stay listed there, as nobody tried them.
module PausesCards
  extend ActiveSupport::Concern

  included do
    before_perform do
      next unless Paused.cards_stopped?

      let_go(Time.current) if Payments.on?
      throw :abort
    end
  end

  private

  # A job that places holds says here how it releases them.
  def let_go(now) = nil
end
