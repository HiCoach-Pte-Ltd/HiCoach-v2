module Requests
  # The one refusal every coach journey service raises: a code from docs/api/README.md and a
  # sentence to show. Controllers answer 409, or 422 when the input itself is not allowed.
  class Refused < StandardError
    INVALID_INPUT_CODES = %w[slot_not_offered invalid_reason invalid_scope invalid_amount invalid_date invalid_time reason_needed
                             one_time_for_series pick_a_time].freeze

    attr_reader :code

    def initialize(code, message)
      @code = code
      super(message)
    end

    def http_status
      INVALID_INPUT_CODES.include?(code) ? 422 : 409
    end
  end
end
