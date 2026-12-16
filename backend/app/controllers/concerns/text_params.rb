# What a page or the app sends, read at the door. NUL characters are taken out of every text sent, before
# any action reads it: Postgres can't store them, and a name, note or place holding one would otherwise be
# a server error wherever it is saved or looked up.
module TextParams
  extend ActiveSupport::Concern

  included do
    before_action { self.params = ActionController::Parameters.new(TextParams.without_nul(request.parameters)) }
  end

  def self.without_nul(value)
    case value
    when String then value.delete("\u0000")
    when Array then value.map { without_nul(_1) }
    when Hash then value.transform_values { without_nul(_1) }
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
