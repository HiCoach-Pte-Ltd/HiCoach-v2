require "test_helper"
require_relative "admin_test_helper"

# "Are you sure?" on the staff panel (admin/shared/_ask): a form carries its question in data-ask, and {name} in it stands
# for what the form's box of that name says when the button is pressed.
class AdminQuestionsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup { sign_in_staff }

  test "the oldest version is asked about with the version typed, and otherwise when none is" do
    get "/admin/app_versions"
    form = css_select("form[action='/admin/app_versions/ios']").sole
    assert_equal "Change the oldest version allowed for iPhones to {version}? Older phones must update before they can use HiCoach.", form["data-ask"]
    assert_equal "Let iPhones on every version use HiCoach?", form["data-ask-empty"]
    assert_boxes_named
  end

  test "a line in the app is asked about with its words, and shown as it is typed" do
    get "/admin/app_versions"
    assert_equal "Show this on top of every screen on iPhones?\n\n{words}", css_select("form[action='/admin/app_versions/ios/notice']").sole["data-ask"]
    assert_equal %w[preview-ios preview-android], css_select("textarea[data-shown-in]").pluck("data-shown-in")
    assert_select "#preview-ios", count: 1
    assert_select "#preview-android", count: 1
  end

  test "a merge is asked about with the sport chosen, also for a name with an apostrophe" do
    kids = Sport.create!(name: "Kids' tennis")
    get "/admin/sports"
    assert_equal "Merge Kids' tennis into {into_id}? Kids' tennis will be gone.", css_select("form[action='/admin/sports/#{kids.id}/merge']").sole["data-ask"]
    assert_boxes_named
  end

  test "every page of the panel carries the script that asks" do
    get "/admin/sports"
    assert_select "script", text: /getAttribute\("data-ask"\)/, count: 1
  end

  # Browsers will be told to run no script written inside an element (config/initializers/content_security_policy.rb).
  test "no page of the panel has a script inside a button, a form or a box" do
    pages = Rails.root.glob("app/views/{admin,layouts/admin}{/**/*,}.html.erb")
    assert_operator pages.size, :>, 50
    assert_empty pages.select { |page| page.read.match?(/\bon(submit|click|input|change|load|error|key\w+)(=["']|: ["'])|href="javascript:/) }.map(&:to_s)
  end

  private

  # A question naming a box its form doesn't have would show staff "{version}".
  def assert_boxes_named
    css_select("form[data-ask]").each do |form|
      form["data-ask"].scan(/\{(\w+)\}/).flatten.each { |name| assert form.at_css("[name='#{name}']"), "#{form["action"]} has no box #{name}" }
    end
  end
end
