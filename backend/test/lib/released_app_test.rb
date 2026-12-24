require "test_helper"

# A release changes the server at once and phones days later, so today's server still has to answer the app on people's
# phones. test/support/released_app.json holds what the API answered when that app was built: every key of
# docs/api/examples with the kinds of value it had, and every address. A new key, example or address is fine. One that
# goes, becomes null or changes its kind breaks a screen on a phone that hasn't updated.
#
# Write the file again when a new app goes to the stores, once the "App versions" page of the admin panel no longer
# lets the older ones in (until the first v2 app is in the stores, whenever this test asks):
#   REMEMBER_RELEASED_APP=1 bin/rails test test/lib/released_app_test.rb
class ReleasedAppTest < ActiveSupport::TestCase
  FILE = Rails.root.join("test/support/released_app.json")
  ADVICE = "An app on people's phones still reads this. Keep it and put what is new under a new name " \
           "(test/lib/released_app_test.rb says when it may go).".freeze

  # { "$.lessons[].title" => ["string"] }: each place in an answer, and the kinds of value found there.
  def kinds(value, path = "$", found = {})
    kind = case value
    when Hash then value.each { |key, v| kinds(v, "#{path}.#{key}", found) } && "object"
    when Array then value.each { |v| kinds(v, "#{path}[]", found) } && "list"
    when nil then "null"
    when true, false then "yes-no"
    when Numeric then "number"
    else "text"
    end
    found[path] = [ *found[path], kind ].uniq.sort
    found
  end

  # What the released app would miss in today's answer. A key inside something the example no longer shows is left out,
  # and so is one that was only ever null: its other kind was never seen.
  def broken(released, today)
    released.filter_map do |path, was|
      next if was == [ "null" ] || (path.end_with?("[]") && !today[path])

      if today[path]
        new = today[path] - was
        "#{path} was #{was.join(' or ')} and can now be #{new.join(' or ')}" if new.any?
      elsif today[path[/\A(.*)\./, 1]]&.include?("object")
        "#{path} is gone"
      end
    end
  end

  def answers = Dir[ExampleMatching::EXAMPLES_DIR.join("*.json")].sort.to_h { [ File.basename(_1), kinds(JSON.parse(File.read(_1))) ] }

  def addresses
    Rails.application.routes.routes.filter_map do |route|
      path = route.path.spec.to_s.delete_suffix("(.:format)").gsub(/:\w+/, ":")
      "#{route.verb} #{path}" if path.start_with?("/api/v1/")
    end.uniq.sort
  end

  test "today's server still answers what the released app reads, at the addresses it asks" do
    if ENV["REMEMBER_RELEASED_APP"]
      FILE.write("#{JSON.pretty_generate(addresses: addresses, answers: answers.transform_values { |a| a.transform_values { _1.join(' or ') } })}\n")
    end
    released = JSON.parse(FILE.read)
    today = answers

    problems = (released["addresses"] - addresses).map { "#{_1} is gone" }
    released["answers"].each do |file, was|
      next problems << "#{file} is gone" unless today[file]

      problems.concat(broken(was.transform_values { _1.split(" or ") }, today[file]).map { "#{file}: #{_1}" })
    end
    assert_empty problems, "#{ADVICE}\n#{problems.join("\n")}"
  end

  test "a key that goes, can be null or changes its kind is found; a new one, and what an example stops showing, isn't" do
    released = kinds({ "a" => 1, "b" => "x", "c" => [ { "d" => "x", "e" => 1 } ], "f" => { "g" => 1 }, "h" => nil })
    today = kinds({ "b" => nil, "c" => [ { "d" => 2 } ], "f" => nil, "h" => nil, "new" => 1 })
    assert_equal [ "$.c[].d was text and can now be number", "$.c[].e is gone", "$.a is gone", "$.b was text and can now be null",
                   "$.f was object and can now be null" ].sort, broken(released, today).sort
    assert_empty broken(released, kinds({ "a" => 1, "b" => "x", "c" => [], "f" => { "g" => 1, "new" => 1 }, "h" => "x" }))
  end
end
