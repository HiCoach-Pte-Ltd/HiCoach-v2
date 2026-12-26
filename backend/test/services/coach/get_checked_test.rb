require "test_helper"

# How a coach gets the "Verified Coach" mark (Q83).
class Coach::GetCheckedTest < ActiveSupport::TestCase
  setup { @daniel = coach_profiles(:daniel) }

  test "a coach nobody has checked sends the ID in the app, never on WhatsApp, and shows the certificate on a call" do
    asked = Coach::GetChecked.for(@daniel)
    assert_equal "Get the Verified Coach mark", asked[:title]
    assert_equal "Message us on WhatsApp. We look at your coaching certificate on a short video call. " \
                 "Send the picture of your ID under Settings, never on WhatsApp.", asked[:line]
    uri = URI(asked[:url])
    assert_equal [ "wa.me", "/6597375966" ], [ uri.host, uri.path ]
    assert_equal "Hi HiCoach, I'd like to get the Verified Coach mark. My name on HiCoach is #{@daniel.user.name}. " \
                 "When can we have a short video call?", CGI.unescape(uri.query.delete_prefix("text="))
  end

  test "while the pictures wait it doesn't ask for them again" do
    IdPicture.create!(coach_profile: @daniel, side: "front", key: "ids/front.jpg", content_type: "image/jpeg", sent_at: Time.current)
    assert_equal "Message us on WhatsApp. We look at your coaching certificate on a short video call.", Coach::GetChecked.for(@daniel)[:line]
  end

  test "with the ID checked only the certificate is left" do
    @daniel.update!(id_checked_at: Time.current)
    assert_equal "Message us on WhatsApp. We look at your coaching certificate on a short video call.", Coach::GetChecked.for(@daniel)[:line]
  end

  test "gone once verified" do
    @daniel.update!(verified_at: Time.current)
    assert_nil Coach::GetChecked.for(@daniel)
  end
end
