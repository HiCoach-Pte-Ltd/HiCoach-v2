# What a screen reader and a keyboard need from a hicoach.app page, checked on every page every test opens
# (test_helper.rb): the pages have more states than one test could name.
module PageReadsWell
  # A hidden part of a page (an error not yet said, a box not yet opened) is checked too: a script shows it as it is.
  FIELDS = "input:not([type=hidden]):not([type=submit]):not([type=button]), select, textarea".freeze
  ID_LISTS = %w[aria-describedby aria-labelledby aria-controls].freeze

  # Each thing wrong with the page, as a line naming where.
  def self.problems(html)
    page = Nokogiri::HTML5(html)
    return [] unless page.at_css("body.web")

    headings(page) + names(page) + links_between(page) + errors(page) + groups(page)
  end

  # One h1, first, and no level skipped after it. A pop-up is read on its own and starts at h2.
  def self.headings(page)
    levels = page.css("main").css("h1, h2, h3, h4, h5, h6").reject { _1.ancestors("[popover], dialog").any? }.map { _1.name[1].to_i }
    found = []
    found << "headings: #{levels.count(1)} h1" unless levels.count(1) == 1
    found << "headings: starts at h#{levels.first}" if levels.any? && levels.first != 1
    levels.each_cons(2) { |a, b| found << "headings: h#{b} after h#{a}" if b > a + 1 }
    found
  end

  # Every field, button, link and picture says what it is.
  def self.names(page)
    fields = page.css(FIELDS).reject { field_name(page, _1) }.map { "no label: #{line(_1)}" }
    controls = page.css("button, a[href], summary, [role=button]").select { name(page, _1).empty? }.map { "no name: #{line(_1)}" }
    pictures = page.css("img:not([alt])").map { "no alt: #{line(_1)}" }
    drawings = page.css("svg:not([aria-label])").reject { hidden?(_1) }.map { "drawing read out: #{line(_1)}" }
    boxes = page.css("[role=dialog], [popover], dialog").reject { _1["role"] == "tooltip" || name_given(page, _1) }.map { "no name: #{line(_1)}" }
    # What a person says to press it ("Pay now") is in what it is called.
    mismatched = page.css("button[aria-label], a[aria-label]").reject { _1["aria-label"].downcase.include?(shown(_1).downcase) }
                     .map { "called something else than it shows: #{line(_1)}" }
    # Asking before something that can't be undone, it says what that does as it opens.
    unsaid = page.css("[popover]:has(.web-button-danger):has(p):not([aria-describedby])").reject { menu?(page, _1) }
                 .map { "asks without saying what it does: #{line(_1)}" }
    fields + controls + pictures + drawings + boxes + mismatched + unsaid
  end

  # A menu ("Report or block") offers more than one thing to do and asks nothing yet: each has its words beside it. Its
  # button is tied to it with popovertarget, so the browser says that it opens something, and whether it is open.
  def self.menu?(page, box)
    box.css("button:not([popovertarget])").size > 1 && page.css("button[popovertarget]").any? { _1["popovertarget"] == box["id"] && !box.css("button").include?(_1) }
  end

  # An id is on one element, and what points at an id finds it.
  def self.links_between(page)
    ids = page.css("[id]:not([type=hidden])").map { _1["id"] }
    twice = ids.tally.select { |_, n| n > 1 }.keys.map { "id twice: #{_1}" }
    lost = page.css(ID_LISTS.map { "[#{_1}]" }.join(", ")).flat_map do |node|
      ID_LISTS.flat_map { |list| node[list].to_s.split }.reject { ids.include?(_1) }.map { "points at no ##{_1}: #{line(node)}" }
    end
    labels = page.css("label[for]").reject { ids.include?(_1["for"]) }.map { "label for no ##{_1['for']}" }
    twice + lost + labels
  end

  # A refused field says which words are its reason, and a refusal is read out.
  def self.errors(page)
    page.css("[aria-invalid=true]:not([aria-describedby])").map { "refused with no reason: #{line(_1)}" } +
      page.css(".web-error:not([role=alert])").reject { said_with_pop_up?(_1) }.map { "refusal not read out: #{line(_1)}" }
  end

  # Words the pop-up around them is described by ("so you pay S$60 for the place") are read as it opens.
  def self.said_with_pop_up?(node)
    words = node.ancestors("[popover][aria-describedby]").first&.[]("aria-describedby").to_s.split
    [ node, *node.ancestors ].any? { words.include?(_1["id"]) }
  end

  # A set of choices has the question with it, and a table's columns their names.
  def self.groups(page)
    page.css("fieldset").reject { _1.at_css("> legend") || name_given(page, _1) }.map { "choices with no question: #{line(_1)}" } +
      page.css("input[type=radio]").reject { _1.ancestors("fieldset, [role=radiogroup]").any? }.map { "choices with no question: #{line(_1)}" } +
      page.css("table").reject { _1.at_css("th[scope]") }.map { "table with no headings: #{line(_1)}" } +
      page.css("[tabindex]").select { _1["tabindex"].to_i.positive? }.map { "out of order: #{line(_1)}" }
  end

  def self.hidden?(node) = [ node, *node.ancestors("[aria-hidden]") ].any? { _1["aria-hidden"] == "true" }

  def self.field_name(page, field)
    return true if name_given(page, field)

    label = field.ancestors("label").first || (field["id"] && page.css("label[for]").find { _1["for"] == field["id"] })
    label && shown(label, read: true).present?
  end

  def self.name_given(page, node)
    node["aria-label"].presence || node["aria-labelledby"].to_s.split.filter_map { |id| page.css("[id]").find { _1["id"] == id }&.text&.strip.presence }.first
  end

  def self.name(page, node) = (name_given(page, node) || shown(node, read: true)).to_s.strip

  # The words in it: with read, the hidden ones a screen reader says too.
  def self.shown(node, read: false)
    copy = node.dup
    copy.css(read ? "[aria-hidden=true], script" : ".web-sr, script").each(&:remove)
    words = copy.text.squish
    read && words.empty? ? copy.css("img[alt]").map { _1["alt"] }.join(" ").squish : words
  end

  def self.line(node) = node.to_html.squish.first(160)

  # Fails the test that opened the page.
  module AfterEachPage
    def process(...)
      super.tap do
        problems = response.media_type == "text/html" ? PageReadsWell.problems(response.body) : []
        raise Minitest::Assertion, "#{request.path} doesn't read well:\n#{problems.uniq.join("\n")}" if problems.any?
      end
    end
  end
end

ActionDispatch::Integration::Session.prepend(PageReadsWell::AfterEachPage)
