require "minitest/mock"

# Signing staff in to the admin panel in tests: Google's token check is stubbed with the claims a
# HiCoach Google Workspace account would carry.
module AdminTestHelper
  def staff_claims(email, name: "Sam Staff", hd: "hicoach.app")
    { uid: "g-#{email}", email: email, name: name, hd: hd }
  end

  # Posts a Google sign-in for these claims and returns the response.
  def google_sign_in(claims)
    Identity::GoogleToken.stub(:verify, claims) do
      post "/admin/sign_in/google", params: { credential: "token" }, as: :json
    end
    response
  end

  # Puts the email on the staff list and signs them in; returns their login.
  def sign_in_staff(email = "sam@hicoach.app", name: "Sam Staff")
    StaffMember.create!(email: email) unless StaffMember.active.exists?(email: email)
    google_sign_in(staff_claims(email, name: name))
    assert_response :ok
    User.find_by!(email: email)
  end
end
