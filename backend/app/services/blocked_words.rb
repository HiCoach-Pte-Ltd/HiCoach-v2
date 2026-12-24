# The offensive words nobody can write in a chat, a review, their profile, the title of a lesson or the words of
# a class, or a note on a booking or a move. A cancellation's note isn't read (spec, "Offensive words";
# Joshua, 23 Dec 2026; Apple asks for a filter where people write to each other). The list is the server's
# setting BLOCKED_WORDS, one word or phrase on each line or between commas, and never this public repository.
# Without it nothing is checked.
#
# Whole words only, capitals or not, so a surname or a place that holds a listed word passes. Chinese is
# written without spaces, so an entry with a Chinese character is found anywhere: list phrases, not single characters.
# shortcut: odd spellings (a star, a digit, extra letters) pass unless they are listed; upgrade if people get round it often.
module BlockedWords
  # Raises Requests::Refused (code) with the word to change, as the person typed it. Nothing is saved then.
  def self.check!(text, code:)
    word = found_in(text)
    raise Requests::Refused.new(code, "Please change the word “#{word}”. HiCoach doesn't allow it.") if word
  end

  # The first listed word in the text, or nil.
  def self.found_in(text)
    # A server without a language set hands settings over as plain bytes.
    list = ENV["BLOCKED_WORDS"].to_s.dup.force_encoding(Encoding::UTF_8).scrub("")
    pattern(list)&.match(plain(text))&.to_s if list.present?
  end

  # The pattern is made again only when the setting changes.
  def self.pattern(list)
    return @pattern if @list == list

    anywhere, whole = list.split(/[,\n]/).map { plain(_1).squish }.reject(&:empty?).uniq.partition { _1.match?(/\p{Han}/) }
    parts = anywhere.map { Regexp.escape(_1) }
    parts << "(?<![\\p{L}\\p{M}\\p{N}])(?:#{whole.map { |w| w.split.map { Regexp.escape(_1) }.join('\s+') }.join('|')})(?![\\p{L}\\p{M}\\p{N}])" if whole.any?
    @pattern = (Regexp.new(parts.join("|"), Regexp::IGNORECASE) if parts.any?)
    @list = list
    @pattern
  end

  # Full-width letters and the like as the usual ones.
  def self.plain(text) = text.to_s.unicode_normalize(:nfkc)
  private_class_method :pattern, :plain
end
