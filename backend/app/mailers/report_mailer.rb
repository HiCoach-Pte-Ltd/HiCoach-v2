# The email to staff that somebody was reported (ReportAlert).
class ReportMailer < ApplicationMailer
  def waiting(to, lines)
    @lines = lines
    mail(to: to, subject: "HiCoach: a new report is waiting")
  end
end
