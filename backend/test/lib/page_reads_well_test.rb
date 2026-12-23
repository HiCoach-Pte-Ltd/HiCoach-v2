require "test_helper"

# The check test_helper.rb runs on every hicoach.app page a test opens.
class PageReadsWellTest < ActiveSupport::TestCase
  def problems(main) = PageReadsWell.problems(%(<html><body class="web"><main>#{main}</main></body></html>))

  test "a page that reads well has nothing to say" do
    assert_empty problems(<<~HTML)
      <h1>Your card</h1><h2>Visa</h2>
      <label for="name">Name</label><input id="name" aria-invalid="true" aria-describedby="name-error">
      <p class="web-error" role="alert" id="name-error">Type a name.</p>
      <label><input type="checkbox"> Tell me</label>
      <button aria-label="Pay now, S$80">Pay now</button>
      <fieldset><legend>For</legend><label><input type="radio" name="for"> Chloe</label></fieldset>
      <div id="sure" popover role="dialog" aria-label="Remove Chloe?" aria-describedby="does">
        <h2>Remove Chloe?</h2><div id="does"><p class="web-error">You pay S$60.</p></div><button class="web-button-danger">Remove</button>
      </div>
    HTML
  end

  {
    "a heading level skipped" => [ "<h1>A</h1><h3>B</h3>", "h3 after h1" ],
    "a page with no heading" => [ "<p>A</p>", "0 h1" ],
    "a field with no label" => [ "<h1>A</h1><input name=a placeholder=Name>", "no label" ],
    "a button with only a drawing" => [ %(<h1>A</h1><button><svg aria-hidden="true"></svg></button>), "no name" ],
    "a button called something else than it shows" => [ %(<h1>A</h1><button aria-label="Close">Done</button>), "something else" ],
    "a picture with no words" => [ "<h1>A</h1><img src=a>", "no alt" ],
    "a reason that isn't there" => [ "<h1>A</h1><label>B<input aria-describedby=gone></label>", "points at no #gone" ],
    "a refused field with no reason" => [ "<h1>A</h1><label>B<input aria-invalid=true></label>", "no reason" ],
    "a refusal nobody hears" => [ "<h1>A</h1><p class=web-error>No.</p>", "not read out" ],
    "choices with no question" => [ "<h1>A</h1><label><input type=radio> B</label>", "no question" ],
    "a table with no headings" => [ "<h1>A</h1><table><tr><td>1</td></tr></table>", "no headings" ],
    "a cost no pop-up says" => [ %(<h1>A</h1><div popover role=dialog aria-label=B><p class=web-error>You pay S$60.</p></div>), "not read out" ],
    "a pop-up that doesn't say what it does" => [
      %(<h1>A</h1><div popover role=dialog aria-label=B><p>He comes off.</p><button class="web-button-danger">Remove</button></div>), "without saying"
    ],
    "a pop-up with no name" => [ "<h1>A</h1><div popover role=dialog>B</div>", "no name" ]
  }.each do |what, (main, said)|
    test("it finds #{what}") { assert_match said, problems(main).join("\n") }
  end
end
