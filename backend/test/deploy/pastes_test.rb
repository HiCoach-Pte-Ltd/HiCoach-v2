require "test_helper"

# The blocks Joshua pastes into Google's Cloud Shell from the pages of the move.
class PastesTest < ActiveSupport::TestCase
  PAGES = %w[live cutover bad-days joshua-steps not-seen-yet].map { Rails.root.join("../docs/deploy/#{_1}.md") }

  # A terminal can take the next pasted line as the answer to a question. In ( ) the whole block is read before the first
  # question, and a key typed into it is gone when it ends.
  test "a pasted block that asks for something is read whole before it asks" do
    asking = PAGES.flat_map { _1.read.scan(/^ *```(?:sh|bash)\n(.*?)^ *```/m).flatten }.map(&:strip).select { _1.match?(/\bread -/) && _1.lines.many? }
    assert_operator asking.size, :>=, 2
    asking.each { assert _1.start_with?("(\n") && _1.match?(/\n *\)\z/), "Put ( and ) around this block:\n#{_1}" }
  end
end
