module PackageLinks
  # How the coach shares a package link: its address, a heading and the ready-made message, for
  # WhatsApp or anywhere else. The message leaves the price to the page, which always shows the
  # package's price as it is now.
  #   heading  "10 hours of tennis with Daniel Reyes"
  #   message  "Hi Lisa, here's my package of 10 hours of tennis. See the price and buy it here:
  #            hicoach.app/p/K7QM4-XP2RD"
  module Share
    def self.call(link)
      package = link.package
      title = Copy.package_title(package.hours, package.sport.name)
      shown = WebAddress.shown(link.url)
      { url: link.url, shown: shown, code: link.display_code,
        heading: "#{title} with #{link.coach_profile.user.name}",
        message: "#{link.payer ? "Hi #{Copy.first_name(link.payer.name)}" : 'Hi'}, here's my package of #{title}. " \
                 "See the price and buy it here: #{shown}" }
    end
  end
end
