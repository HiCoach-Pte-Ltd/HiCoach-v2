module Chat
  # The web addresses in a message, which the app and hicoach.app make tappable (spec, "Chat, 8 Dec 2026";
  # Recommended: Claude's choice, 23 Dec 2026). Anyone can have sent one, so what is shown is what opens: only
  # http and https typed in full, a site's name in plain letters (a look-alike letter from another alphabet
  # leaves it as text), and no name before the site ("https://hicoach.app@other.example"). The page behind it
  # is never fetched.
  module Links
    SITE = /(?>(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+[a-z][a-z0-9-]*[a-z0-9](?::\d{1,5})?)/i
    REST = %r{[/?#](?:[a-z0-9\-._~:/?#@!$&'()*+,;=]|%\h\h)*}i
    LINK = %r{(?<![a-z0-9])https?://#{SITE}(?![\p{L}\p{M}\p{N}@%_\\-]|:[^\s])(?:#{REST})?}i

    # The text cut at its links: [text, whether it is a link], in order; joined again they are the text.
    def self.parts(text)
      parts = []
      from = 0
      while (found = LINK.match(text, from))
        link = trimmed(found[0])
        parts << [ text[from...found.begin(0)], false ] if found.begin(0) > from
        parts << [ link, true ]
        from = found.begin(0) + link.length
      end
      parts << [ text[from..], false ] if from < text.length
      parts
    end

    # For the app: nil for a message without a link, and for a card.
    def self.json(message)
      parts = parts(message.body) unless message.card
      parts.map { |text, link| { text: text, link: link } } if parts&.any?(&:last)
    end

    # The text with its links as a browser reads them ("%66" is "f"), for the word filter.
    def self.read(text)
      parts(text).select(&:last).map { |link, _| link.b.gsub(/%(\h\h)/) { $1.hex.chr }.force_encoding(Encoding::UTF_8).scrub("") }.join("\n")
    end

    # HiCoach's own page, which opens without asking first, as in the app (web_links.dart's isOwnPage).
    def self.own?(link)
      [ WebAddress::DEFAULT, WebAddress.base ].any? { |site| link == site || link.start_with?("#{site}/") }
    end

    # A sentence's own full stop or bracket after a link isn't part of it.
    def self.trimmed(link)
      loop do
        cut = link.sub(/[.,;:!?'*]+\z/, "")
        cut = cut.delete_suffix(")") if cut.end_with?(")") && cut.count(")") > cut.count("(")
        return cut if cut == link

        link = cut
      end
    end
    private_class_method :trimmed
  end
end
