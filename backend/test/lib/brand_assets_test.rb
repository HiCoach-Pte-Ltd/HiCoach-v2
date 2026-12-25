require "test_helper"

# The brand stylesheet and its fonts must be served by the asset pipeline
# (docs/brand.md). A missing font file would silently fall back to system fonts.
class BrandAssetsTest < ActiveSupport::TestCase
  FONTS = %w[
    Sora-SemiBold.woff2 Sora-Bold.woff2 Sora-ExtraBold.woff2
    PlusJakartaSans-Regular.woff2 PlusJakartaSans-Medium.woff2 PlusJakartaSans-SemiBold.woff2
  ].freeze

  test "brand stylesheet and every font it names are in the asset load path" do
    load_path = Rails.application.assets.load_path
    css = load_path.find("brand.css")
    assert css, "brand.css is missing"

    referenced = css.content.scan(/url\("([^"]+)"\)/).flatten
    assert_equal FONTS.sort, referenced.sort
    FONTS.each { |font| assert load_path.find(font), "#{font} is missing" }
  end

  test "primary brand colours match docs/brand.md" do
    css = Rails.application.assets.load_path.find("brand.css").content
    { "--emerald-500" => "#09C07A", "--emerald-700" => "#007D53", "--ink" => "#0B1311", "--paper" => "#F6FAF8" }.each do |token, hex|
      assert_includes css, "#{token}: #{hex}"
    end
  end

  # Brand: "Support system text scaling". A text size in px ignores the size a person sets in their browser.
  test "the student pages are sent with their text sizes in rem and everything else in px" do
    sent = Rails.application.assets.load_path.find("web.css").compiled_content
    assert_includes sent, ".web-page-title { margin: var(--space-2) 0 0; font: 700 1.625rem/2.0rem var(--font-display);"
    assert_includes sent, ".web-icon { display: block; flex: none; width: 24px; height: 24px; }"
    assert_empty sent.scan(/(?<![\w-])(?:font|font-size|line-height):[^;}]*\dpx[^;}]*/)
  end

  # An iPhone zooms in on a box with words under 16px and stays zoomed, so the page scrolls sideways until it is pinched back.
  test "on a phone every box of the panel that is typed or picked in has words of 16px" do
    phone = Rails.root.join("app/assets/stylesheets/admin.css").read.scan(/^@media \(max-width: 640px\) \{\n(.*?)^\}/m).join
    assert_includes phone, "body.admin :is(input, select, textarea) { font-size: 16px; }"
  end

  # Grey 2 is 2.9:1 on Paper, under the 4.5:1 text needs: placeholder and disabled text only.
  test "no page's words are Grey 2" do
    sheets = Rails.root.glob("app/assets/stylesheets/*.css").reject { |sheet| sheet.basename.to_s == "brand.css" }
    rules = sheets.flat_map { |sheet| sheet.read.scan(/[^{}]*\{[^{}]*\}/) }
    assert_operator rules.size, :>, 300
    assert_empty rules.grep(/[{;\s]color:\s*var\(--grey-2\)/).grep_v(/placeholder|disabled/)
  end

  # Brand: "focus ring (2px Emerald 700)". A coach's card draws the ring round the whole card, not its link;
  # what Tab never reaches (tabindex -1: a pop-up, a message, a payment form) is no control, it takes the focus only
  # so that it is read.
  test "no control on the student pages goes without the focus ring" do
    rules = Rails.root.join("app/assets/stylesheets/web.css").read.scan(/([^{}]*)\{([^{}]*)\}/)
    without = rules.select { |_, body| body.match?(/outline:\s*(none|0)\b/) }.map { |selector, _| selector.lines.last.strip }
    assert_equal [ "[tabindex=\"-1\"]:focus-visible", ".web-explore-link:focus-visible" ], without
  end

  # Windows' contrast colours take every fill away: a picked day that is only a green tile then looks like the others.
  test "what is picked still shows in a computer's own contrast colours" do
    { "web.css" => /aria-current\]|aria-pressed="true"|input:checked\)?\z/, "admin.css" => /is-current/ }.each do |sheet, picked|
      css = Rails.root.join("app/assets/stylesheets", sheet).read
      contrast = css[/^@media \(forced-colors: active\) \{\n(.*?)^\}/m, 1].to_s
      rules = css.sub(contrast, "").scan(/([^{}]*)\{([^{}]*)\}/).select { |_, body| body.include?("background:") }
      filled = rules.flat_map { |selectors, _| selectors.sub(%r{.*\*/}m, "").split(",").map(&:strip) }.grep(picked).uniq
      refute_empty filled, sheet
      assert_empty filled.reject { |selector| contrast.include?(selector) }, sheet
      mixed = contrast.scan(/([^{}]*)\{/).flatten.select { |list| list.split(",").partition { |one| one.include?(":has(") }.none?(&:empty?) }
      assert_empty mixed, "a browser without :has() would drop the other selectors too"
    end
  end

  # The booking page's sign-in pop-up stuck to the top edge: the page's column takes its parts' margins away.
  test "a pop-up opens in the middle of the screen, whatever column it stands in" do
    rules = Rails.root.join("app/assets/stylesheets/web.css").read.scan(/([^{}]*)\{([^{}]*)\}/)
    centred = rules.select { |_, body| body.include?("margin: auto;") }.map { |selector, _| selector.lines.last.strip }
    assert_includes centred, ".web-popover[popover]", "it has to win over a rule like .web-booking > *"
  end

  # A name of 80 letters without a space would otherwise make the page wider than the phone.
  test "text with no space to break at goes on to the next line, on the student pages and in the admin panel" do
    { "web.css" => "body.web", "admin.css" => "body.admin" }.each do |file, body|
      rule = Rails.root.join("app/assets/stylesheets", file).read[/^#{Regexp.escape(body)} \{[^}]*\}/]
      assert_includes rule, "overflow-wrap: break-word", file
    end
  end
end
