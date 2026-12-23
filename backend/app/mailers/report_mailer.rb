# The emails to staff that somebody was reported (ReportAlert), or that work waits for them (StaffWork).
class ReportMailer < ApplicationMailer
  def waiting(to, lines, subject: "HiCoach: a new report is waiting")
    @lines = lines
    mail(to: to, subject: subject)
  end
end
