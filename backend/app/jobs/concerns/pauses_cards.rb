# A job that holds or charges cards for what is booked: it does nothing while staff have stopped that (Paused). It looks
# for whatever is due each time it runs, so the first run afterwards takes up what waited.
module PausesCards
  extend ActiveSupport::Concern

  included { before_perform { throw :abort if Paused.cards_stopped? } }
end
