# Free text from a page or the app, read once at the door: text only, without NUL characters
# (Postgres can't store them). A list, an object, a number or nothing is no text (nil).
module TextParams
  private

  def text_param(key)
    value = params[key]
    value.delete("\u0000") if value.is_a?(String)
  end
end
