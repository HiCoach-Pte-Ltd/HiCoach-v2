require "test_helper"

# What the server is shipped with (Dockerfile): the app and what it runs on, not what it is tested with.
class ServerImageTest < ActiveSupport::TestCase
  test "the gems for development and tests stay out" do
    left_out = Rails.root.join("Dockerfile").read[/BUNDLE_WITHOUT="([^"]+)"/, 1].split(":").map(&:to_sym)
    groups = Bundler.definition.groups - [ :default ]
    assert_equal groups.sort, left_out.sort
  end

  test "the tests, with their made-up people, stay out, and so does every key" do
    ignored = Rails.root.join(".dockerignore").readlines(chomp: true)
    %w[/test /.git/ /.env* /config/master.key /config/credentials/*.key].each { assert_includes ignored, _1 }
  end
end
