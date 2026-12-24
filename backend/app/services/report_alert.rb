# Tells staff by email that a chat, a coach's profile or a review was reported (spec, "Reporting a review or a coach's
# profile", 24 Dec 2026): how many of each, and where to read them. No name and nothing anybody wrote: an inbox isn't
# the place for it. It goes to REPORTS_EMAIL, or else to Emails::HELP. The test site sends it only with an address set.
module ReportAlert
  EVERY = 15.minutes
  # The minutes ReportAlertJob runs at (config/recurring.yml): 12, 27, 42 and 57.
  OFFSET = 12.minutes
  # A report saved in the very second a run starts is the next run's.
  SETTLED = 1.minute

  # What was reported: how it is said, the open reports, and the admin page that lists them.
  KINDS = [
    [ "chat", -> { ChatReport.not_dealt_with }, ->(to) { to.admin_chats_path(view: "reported") } ],
    [ "coach's profile", -> { ProfileReport.not_dealt_with }, ->(to) { to.admin_profile_reports_path } ],
    [ "review", -> { ReviewReport.open }, ->(to) { to.admin_reviews_path } ]
  ].freeze

  # The 15 minutes this run is for, whenever in them it gets to start: no report is told twice.
  # shortcut: a run that never happens (the jobs were off) leaves its reports untold by email; the numbers in the
  # admin menu still show them. Mark each report as told once that matters.
  def self.send_for(now)
    return unless to && Emails.on?

    till = Time.zone.at((now - OFFSET).to_i / EVERY.to_i * EVERY.to_i) + OFFSET - SETTLED
    lines = lines((till - EVERY)...till)
    ReportMailer.waiting(to, lines).deliver_later if lines.any?
  end

  def self.to = ENV["REPORTS_EMAIL"].presence || (Emails::HELP unless ENV["HICOACH_STAGING"] == "1")

  # [["2 chats were reported", "https://admin.hicoach.app/chats?view=reported"], ...]
  def self.lines(times)
    KINDS.filter_map do |what, open, path|
      count = open.call.where(created_at: times).count
      [ said(count, what), link(path) ] if count.positive?
    end
  end

  # path: a route's name, or what makes the path from all of them.
  def self.link(path) = "#{base}#{path.to_proc.call(Rails.application.routes.url_helpers)}"

  def self.said(count, what) = count == 1 ? "1 #{what} was reported" : "#{count} #{what.pluralize} were reported"
  def self.base = ENV["ADMIN_HOST"].present? ? "https://#{ENV["ADMIN_HOST"]}" : WebAddress.base
  private_class_method :lines, :said, :base
end
