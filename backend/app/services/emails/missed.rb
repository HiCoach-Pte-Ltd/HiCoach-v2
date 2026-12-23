module Emails
  # Urgent emails, and those about what a coach cancelled, that never reached the job queue (Urgent.send_for and the queue are two databases, so one can
  # be down while the other works): the notice says neither sent nor left out. LapseRequestsJob asks every
  # minute, so the person gets the email late rather than never (Joshua, 21 Dec 2026).
  #
  # shortcut: reads the last hours' notices without an index of its own, add one on created_at once
  # notifications number in the millions.
  class Missed
    # Not before UrgentEmailJob has had its wait and its tries, and not once the news is old.
    AFTER = 15.minutes
    UNTIL = 3.hours
    KINDS = [ *Urgent::KINDS, *UrgentClass::KINDS, *Urgent::PACKAGE_KINDS, *Cancelled::KINDS ].freeze

    def initialize(now:)
      @now = now
    end

    def call
      Notification.where(kind: KINDS, emailed_at: nil, email_skipped_at: nil, created_at: (@now - UNTIL)..(@now - AFTER)).find_each do |notice|
        email = Cancelled.about?(notice) ? Cancelled : Urgent
        email.after_push(notice) if email.wanted?(notice)
      end
    end
  end
end
