# The live server stands behind Google's load balancer (docs/deploy/live.md), which adds its own address after the
# person's in X-Forwarded-For. Rails takes the last address it doesn't know as the person's, so without this every
# visitor would count as one, and the limits on sign-in tries and page openings would shut everybody out together.
#
# LOAD_BALANCER_IPS holds that address, or several with commas between. For IPv6 it is a range: Google may add any address
# of the front door's /64. Unset (the test site, development) nothing changes. An address that isn't one stops the
# server from starting, so a slip shows at the deploy.
module LoadBalancer
  def self.trusted_proxies(ips)
    ActionDispatch::RemoteIp::TRUSTED_PROXIES + ips.to_s.split(",").map { IPAddr.new(_1.strip) }
  end
end
