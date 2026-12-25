require "test_helper"

# How a coach gets the "Verified Coach" mark (question Q83, waits for Joshua).
class Coach::GetCheckedTest < ActiveSupport::TestCase
  setup { @daniel = coach_profiles(:daniel) }

  test "a coach nobody has checked is asked for a video call, never for a picture of an ID" do
    asked = Coach::GetChecked.for(@daniel)
    assert_equal "Get the Verified Coach mark", asked[:title]
    assert_equal "Message us on WhatsApp. We look at your ID and coaching certificate on a short video call. " \
                 "Please don't send pictures of your ID.", asked[:line]
    uri = URI(asked[:url])
    assert_equal [ "wa.me", "/6597375966" ], [ uri.host, uri.path ]
    assert_equal "Hi HiCoach, I'd like to get the Verified Coach mark. My name on HiCoach is #{@daniel.user.name}. " \
                 "When can we have a short video call?", CGI.unescape(uri.query.delete_prefix("text="))
  end

  test "with the ID checked only the certificate is left" do
    @daniel.update!(id_checked_at: Time.current)
    assert_includes Coach::GetChecked.for(@daniel)[:line], "We look at your coaching certificate on"
  end

  test "gone once verified" do
    @daniel.update!(verified_at: Time.current)
    assert_nil Coach::GetChecked.for(@daniel)
  end
end
