# The emails to staff that somebody was reported (ReportAlert), or that work waits for them (StaffWork).
class ReportMailer < ApplicationMailer
  # day: of a morning's list. Not sent on a later day: its numbers are old, and that day has a list of its own.
  def waiting(to, lines, subject: "HiCoach: a new report is waiting", day: nil)
    return if day && day != Date.current

    @lines = lines
    mail(to: to, subject: subject)
  end
end
