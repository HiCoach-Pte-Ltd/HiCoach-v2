require "test_helper"

# A probe controller that exists only in this test, so require_role! is covered
# without adding a production endpoint for it.
class RoleProbeController < Api::V1::BaseController
  before_action :authenticate_user!
  before_action -> { require_role!(:admin) }

  def show
    render json: { ok: true }
  end
end

class Api::V1::BaseControllerTest < ActionController::TestCase
  include Devise::Test::ControllerHelpers
  tests RoleProbeController

  setup do
    @routes = ActionDispatch::Routing::RouteSet.new
    @routes.draw { get "role_probe", to: "role_probe#show" }
  end

  test "require_role! answers 403 forbidden for a user without the role" do
    sign_in users(:daniel)
    get :show
    assert_response :forbidden
    assert_equal({ "error" => { "code" => "forbidden", "message" => "You do not have access to this." } }, response.parsed_body)
  end

  test "require_role! lets a user with the role through" do
    admin = User.create!(email: "admin@example.sg", name: "Admin", roles: %w[admin])
    sign_in admin
    get :show
    assert_response :success
  end

  test "no user at all is 401 unauthorized, not 403" do
    get :show
    assert_response :unauthorized
    assert_equal "unauthorized", response.parsed_body.dig("error", "code")
  end
end
