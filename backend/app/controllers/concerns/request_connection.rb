# Who is counted as one connection by the limits on codes and passwords (EmailCodeLimits,
# PasswordTryLimits), on hicoach.app's pages (Web::BaseController) and on the staff sign-in: an IPv4 address, or an
# IPv6 /64. A home or a phone is handed a whole /64, so counting each IPv6 address apart would let one person try
# without end. ipv6: another size, where a wider one holds nobody else up.
module RequestConnection
  private

  def connection(ipv6: 64)
    ip = IPAddr.new(request.remote_ip).native
    ip.ipv6? ? ip.mask(ipv6).to_s : ip.to_s
  rescue IPAddr::Error
    request.remote_ip.to_s
  end
end
