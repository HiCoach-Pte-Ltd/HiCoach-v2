require "test_helper"

class ApiCorsTest < ActiveSupport::TestCase
  ORIGIN = "https://coach.hicoach.app".freeze
  APP = ->(_env) { [ 200, { "content-type" => "application/json" }, [ "{}" ] ] }

  def call(path: "/api/v1/me", method: "GET", origin: ORIGIN, preflight: false)
    env = Rack::MockRequest.env_for(path, method: method)
    env["HTTP_ORIGIN"] = origin if origin
    env["HTTP_ACCESS_CONTROL_REQUEST_METHOD"] = "GET" if preflight
    ApiCors.new(APP).call(env)
  end

  def with_origins(value)
    old = ENV["CORS_ORIGINS"]
    ENV["CORS_ORIGINS"] = value
    yield
  ensure
    ENV["CORS_ORIGINS"] = old
  end

  test "an entry with a star lets Firebase's preview addresses call the API, and nothing else" do
    with_origins("https://hicoach-coach--*.web.app") do
      assert ApiCors.allowed?("https://hicoach-coach--pr-12-ab12cd34.web.app")
      assert_not ApiCors.allowed?("https://hicoach-coach--x.evil.web.app")
      assert_not ApiCors.allowed?("https://hicoach-coach--x.web.app.evil.com")
      assert_not ApiCors.allowed?("http://hicoach-coach--x.web.app")
      assert_not ApiCors.allowed?("https://hicoach-coach.web.app")
      assert_not ApiCors.allowed?(nil)

      _, headers, = call(origin: "https://hicoach-coach--pr-12-ab12cd34.web.app")
      assert_equal "https://hicoach-coach--pr-12-ab12cd34.web.app", headers["access-control-allow-origin"]
    end
  end

  test "a listed origin may call the API, and is told so" do
    with_origins("http://localhost:8080, #{ORIGIN}/") do
      status, headers, = call
      assert_equal 200, status
      assert_equal ORIGIN, headers["access-control-allow-origin"]
      assert_equal "Origin", headers["vary"]
    end
  end

  test "a listed origin may read the time on an answer, for a computer whose clock is wrong" do
    with_origins(ORIGIN) do
      assert_equal "Date", call[1]["access-control-expose-headers"]
      assert_nil call(origin: "https://evil.example")[1]["access-control-expose-headers"]
    end
  end

  test "the preflight of a listed origin allows the methods and the Authorization header" do
    with_origins(ORIGIN) do
      status, headers, = call(method: "OPTIONS", preflight: true)
      assert_equal 204, status
      assert_equal ORIGIN, headers["access-control-allow-origin"]
      assert_includes headers["access-control-allow-methods"], "PATCH"
      assert_includes headers["access-control-allow-headers"], "Authorization"
      assert_nil headers["access-control-allow-credentials"]
    end
  end

  test "an origin not listed, or none listed, gets no permission" do
    with_origins(ORIGIN) do
      _, headers, = call(origin: "https://evil.example")
      assert_nil headers["access-control-allow-origin"]
      status, headers, = call(origin: "https://evil.example", method: "OPTIONS", preflight: true)
      assert_equal 204, status
      assert_nil headers["access-control-allow-origin"]
    end
    with_origins(nil) do
      _, headers, = call
      assert_nil headers["access-control-allow-origin"]
    end
  end

  test "paths outside /api/ are left alone" do
    with_origins(ORIGIN) do
      _, headers, = call(path: "/up")
      assert_nil headers["access-control-allow-origin"]
      assert_nil headers["vary"]
    end
  end
end

class ApiCorsInstalledTest < ActionDispatch::IntegrationTest
  test "the API answers a listed origin's preflight" do
    old = ENV["CORS_ORIGINS"]
    ENV["CORS_ORIGINS"] = "https://coach.hicoach.app"
    process :options, "/api/v1/me", headers: { "Origin" => "https://coach.hicoach.app", "Access-Control-Request-Method" => "GET" }
    assert_response :no_content
    assert_equal "https://coach.hicoach.app", response.headers["access-control-allow-origin"]
  ensure
    ENV["CORS_ORIGINS"] = old
  end
end
