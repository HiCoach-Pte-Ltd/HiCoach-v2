require "test_helper"
require Rails.root.join("lib/middleware/load_balancer")

class LoadBalancerTest < ActiveSupport::TestCase
  PERSON = "203.0.113.7".freeze
  BALANCER = "198.51.100.20".freeze

  def caller_seen(forwarded, ips:)
    app = ->(env) { [ 200, {}, [ ActionDispatch::Request.new(env).remote_ip ] ] }
    env = Rack::MockRequest.env_for("/", "REMOTE_ADDR" => "169.254.1.1", "HTTP_X_FORWARDED_FOR" => forwarded)
    ActionDispatch::RemoteIp.new(app, true, LoadBalancer.trusted_proxies(ips)).call(env).last.first
  end

  test "behind the load balancer a request is the person's, not the load balancer's" do
    assert_equal PERSON, caller_seen("#{PERSON}, #{BALANCER}", ips: BALANCER)
    assert_equal PERSON, caller_seen("#{PERSON}, 2001:db8::20", ips: "#{BALANCER}, 2001:db8::20")
  end

  test "any address of the load balancer's IPv6 range is its own, and a person who comes by IPv6 is seen" do
    ips = "#{BALANCER},2001:db8:0:9::/64"
    assert_equal "2001:db8:5:5::7", caller_seen("2001:db8:5:5::7, 2001:db8:0:9:1:2:3:4", ips:)
    assert_equal "2001:db8:5:5::7", caller_seen("192.0.2.99, 2001:db8:5:5::7, 2001:db8:0:9::", ips:)
    assert_equal PERSON, caller_seen("#{PERSON}, #{BALANCER}", ips:)
  end

  test "an address the person made up in front of their own is not believed" do
    assert_equal PERSON, caller_seen("192.0.2.99, #{PERSON}, #{BALANCER}", ips: BALANCER)
    assert_equal PERSON, caller_seen("192.0.2.99, #{PERSON}", ips: BALANCER)
  end

  test "with none set nothing changes" do
    assert_equal PERSON, caller_seen(PERSON, ips: nil)
    assert_equal PERSON, caller_seen(PERSON, ips: "")
  end

  test "an address that isn't one stops the server from starting" do
    assert_raises(IPAddr::Error) { LoadBalancer.trusted_proxies("34.1.2") }
  end
end
