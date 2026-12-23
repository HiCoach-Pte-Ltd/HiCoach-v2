# Admin forms that add something new each time they are sent.
module AdminFormsHelper
  # An id made for this form alone, which what it adds takes as its own: sent twice, by a double press or a
  # connection that dropped, it adds one. The page opened again has another, so a second point can still be added.
  def press_field = hidden_field_tag(:press, SecureRandom.uuid, id: nil, autocomplete: "off")
end
