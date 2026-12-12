module ApplicationHelper
  # Words for a page's script, inside double quotes: "<%= script_text(Copy.refusal("x")) %>". `j` alone
  # gives a plain string, so ERB then HTML-escapes it and an apostrophe reaches the person as "&#39;".
  # escape_javascript already makes the text safe in a script (quotes, new lines and "</" escaped).
  def script_text(text) = escape_javascript(text).html_safe
end
