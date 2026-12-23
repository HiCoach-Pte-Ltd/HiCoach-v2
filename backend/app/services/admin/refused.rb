module Admin
  # An admin panel action that can't be done; the message is the words to show staff.
  # field: the name of the box to put right, if it is one box; the page puts the keyboard there.
  class Refused < StandardError
    attr_reader :field

    def initialize(message = nil, field: nil)
      super(message)
      @field = field
    end
  end
end
