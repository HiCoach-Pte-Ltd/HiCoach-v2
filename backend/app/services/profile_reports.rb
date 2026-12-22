# "Report this coach" (spec, "Reporting a review or a coach's profile"): sends HiCoach what is wrong with a
# coach's profile, as "Report this chat" does for a chat (Chat::Report). The coach isn't told, and nothing is
# hidden: staff look at it in the admin panel. Sent again while the first is open, it keeps the first.
module ProfileReports
  LINE = "Thanks. HiCoach will look at this profile.".freeze

  # Returns the line to show. invalid_report without a reason or with one over 500 characters. Whether the
  # person may report this coach is the caller's to check (Student::Reports: not their own profile).
  def self.call(coach:, reporter:, reason:, now:)
    reason = reason.is_a?(String) ? reason.delete("\u0000").gsub("\r\n", "\n").strip : ""
    unless reason.present? && reason.length <= ProfileReport::REASON_MAX
      raise Requests::Refused.new("invalid_report", Copy.refusal("report_reason"))
    end

    ProfileReport.create_or_find_by!(coach_profile_id: coach.id, reporter_id: reporter.id, dealt_with_at: nil) do |made|
      made.reason = reason
      made.created_at = now
      made.updated_at = now
    end
    LINE
  end
end
