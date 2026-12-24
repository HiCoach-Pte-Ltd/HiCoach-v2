# What a page or the app sends, read at the door. NUL characters are taken out of every text sent, before
# any action reads it: Postgres can't store them, and a name, note or place holding one would otherwise be
# a server error wherever it is saved or looked up.
#
# The invisible marks that turn the direction of what follows go too: one left open in a name had the rest of
# HiCoach's own sentence, amounts and dates with it, read backwards. Arabic or Hebrew needs none of them.
module TextParams
  extend ActiveSupport::Concern

  # Looked for before anything is copied: String#delete builds a table of about 1 KB for every word it is asked about.
  TAKEN_OUT = /[\u0000\u202A-\u202E\u2066-\u2069]/

  included do
    before_action { self.params = ActionController::Parameters.new(TextParams.tidy(request.parameters)) }
  end

  def self.tidy(value)
    case value
    when String then value.match?(TAKEN_OUT) ? value.gsub(TAKEN_OUT, "") : value
    when Array then value.map { tidy(_1) }
    when Hash then value.transform_values { tidy(_1) }
    else value
    end
  end

  private

  # Optional free text: a list, an object, a number or nothing is no text (nil).
  def text_param(key)
    value = params[key]
    value if value.is_a?(String)
  end
end
