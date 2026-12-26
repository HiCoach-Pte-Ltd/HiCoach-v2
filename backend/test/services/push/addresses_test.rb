require "test_helper"

# Every address a notice can open, as the server's own files write it, with an example of each part that is filled in: a
# lesson's or class's id, a coach's address, a link's code. The app's test gives each one its screen
# (mobile/test/app/push_opening_test.dart). It runs for the list below, not for these files, so an address the server
# starts to send turns this red first, and the app's test once it is in the list: both on the same pull request.
class PushAddressesTest < ActiveSupport::TestCase
  LIST = Rails.root.join("../docs/api/examples/notice_addresses.json")
  # The student website's pages come from the urgent emails, whose page the push opens too.
  FILES = %w[push/**/*.rb reminders/**/*.rb notice_list.rb emails/urgent*.rb].freeze
  WORDS = /"((?:\#\{[^}]*\}|[^"#\n])*)"/
  PAGE = %r{\A(?:account|home|/?g)/}
  SCREEN = %r{\A(?:/|\#\{ADDRESS\})[a-z?]}
  LESSON = "00000000-0000-4000-8000-000000000001"
  CODE = "K7QM4-XP2RD"

  test "each address the server writes in a notice is in the list the app has screens for" do
    lines = Dir[*FILES, base: Rails.root.join("app/services")].flat_map { Rails.root.join("app/services", _1).readlines }
    written = lines.grep_v(/\A\s*#/).flat_map { |line| line.scan(WORDS).flatten }
    addresses = written.grep(Regexp.union(PAGE, SCREEN)).map { filled_in(_1) }.uniq.sort

    assert_equal addresses, JSON.parse(LIST.read),
                 "A notice opens another address: put it in docs/api/examples/notice_addresses.json, and give it its " \
                 "screen in mobile/test/app/push_opening_test.dart (_screens)"
  end

  private

  def filled_in(written)
    address = written.gsub(/\#\{([^}]*)\}/) do
      case $1
      when "ADDRESS" then "/briefing"
      when "date.iso8601" then "2026-12-14"
      when /strftime/ then "2026-12"
      when /wanted_query/ then "length=60&wanted=2026-12-16T19%3A00%3A00%2B08%3A00"
      when /slug/ then "daniel-reyes"
      when %r{code|'/p/'} then CODE
      else LESSON
      end
    end
    written.match?(PAGE) ? "https://hicoach.app/#{address.delete_prefix('/')}" : address
  end
end
