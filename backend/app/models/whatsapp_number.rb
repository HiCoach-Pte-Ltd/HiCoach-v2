# A WhatsApp number as HiCoach keeps it: "+" and the digits with the country code, "+6591234567", so
# wa.me can open its chat (spec, "Chat, 8 Dec 2026"). It is not checked with a code by SMS, which
# costs money for each message; it only has to look like a number.
module WhatsappNumber
  FORMAT = /\A\+\d{8,15}\z/
  ASK = "Type your WhatsApp number, like 9123 4567, or with its country code, like +60 12 345 6789.".freeze

  # "9123 4567" -> "+6591234567" (8 digits are a Singapore number); "+60 12-345 6789" -> "+60123456789".
  # Anything else comes back nil.
  def self.normalize(text)
    number = text.to_s.gsub(/[\s\-().]/, "")
    number = "+65#{number}" if number.match?(/\A\d{8}\z/)
    number.match?(FORMAT) ? number : nil
  end

  # "+65 9123 4567" for a Singapore number; others as kept.
  def self.display(number)
    return nil if number.blank?

    match = /\A\+65(\d{4})(\d{4})\z/.match(number)
    match ? "+65 #{match[1]} #{match[2]}" : number
  end

  # The address that opens the number's chat in WhatsApp.
  def self.chat_url(number) = "https://wa.me/#{number.delete_prefix('+')}"
end
