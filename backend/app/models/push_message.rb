# One push HiCoach tried to send to one phone (Push.deliver): what it said, the app address it opens,
# whether it was an alarm, and what became of it. Kept 90 days (docs/data-retention.md); slice 15's
# clean-up job deletes older rows. push_device is empty once the phone is gone. A chat message's push
# (Push.send_for_chat) names its message, not a notice, and keeps no words of it: body is empty, so the
# chat's text is read only on the admin's chat page, which records each opening. A reminder's push
# (Reminders::Run) names neither: its kind is "reminder".
#
#   sent           Firebase took it
#   recorded_only  no Firebase project is set (Push::Recorder): nothing left the server
#   failed         Firebase refused it or couldn't be reached; answer says what it said
class PushMessage < ApplicationRecord
  OUTCOMES = %w[sent recorded_only failed].freeze

  belongs_to :user
  belongs_to :push_device, optional: true
  belongs_to :notification, optional: true
  belongs_to :message, optional: true

  validates :outcome, inclusion: { in: OUTCOMES }
  validate :about_something

  private

  # Every push is a notice's, a chat message's or a reminder's (Reminders::Words::KIND, which is about
  # things waiting, not one record).
  def about_something
    return if notification_id || message_id || kind == Reminders::Words::KIND

    errors.add(:base, "names neither a notice nor a chat message")
  end
end
