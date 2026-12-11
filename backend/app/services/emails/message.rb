module Emails
  # What an email says: its subject, its lines, and its one button.
  Message = Struct.new(:subject, :lines, :button, :url, keyword_init: true)
end
