# Who is counted as one connection by the limits on codes and passwords (EmailCodeLimits,
# PasswordTryLimits) and on hicoach.app's pages (Web::BaseController): an IPv4 address, or an IPv6 /64. A home or a phone is handed a whole /64, so
# counting each IPv6 address apart would let one person try without end.
module RequestConnection
  private

  def connection
    ip = IPAddr.new(request.remote_ip).native
    ip.ipv6? ? ip.mask(64).to_s : ip.to_s
  rescue IPAddr::Error
    request.remote_ip.to_s
  end
end
