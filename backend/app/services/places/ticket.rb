module Places
  # A suggestion as a browser page sends it back when the person picks it: Google's id for the place
  # and the name it was shown under, signed so that neither can be changed on the way. The distance
  # charge is worked out from the id and the coach reads the name, so the two must belong together.
  # A ticket is good for an hour and nothing is stored for it.
  module Ticket
    LIFE = 1.hour
    PURPOSE = :place_pick

    Picked = Data.define(:google_place_id, :name)

    def self.for(suggestion)
      verifier.generate([ suggestion.google_place_id, suggestion.name ], expires_in: LIFE, purpose: PURPOSE)
    end

    # The suggestion the ticket was made for; nil for one that is wrong or has run out.
    def self.read(ticket)
      id, name = verifier.verified(ticket.to_s, purpose: PURPOSE)
      id.is_a?(String) && name.is_a?(String) ? Picked.new(google_place_id: id, name: name) : nil
    end

    def self.verifier = Rails.application.message_verifier("places/ticket")
    private_class_method :verifier
  end
end
