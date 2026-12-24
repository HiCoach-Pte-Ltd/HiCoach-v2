module Requests
  # What Coach::SentAgain and Student::SentAgain ask alike of a change that was sent before. @user is the login;
  # side is "coach" or "student".
  module SentAgain
    # The other side's request to move a lesson, answered this way by this login. starts_at: the time picked, if any.
    def reschedule_answer?(request, accept:, starts_at: nil)
      request.reload
      answered?(request, accept) && (!accept || starts_at.nil? || request.new_starts_at == starts_at)
    end

    # The words, and the files with them, this login has sent about a lesson.
    def disagreement?(lesson, text:, file_ids:)
      sent = lesson.reload.disagreement
      by, words = sent&.side == side ? [ sent.opened_by_id, sent.reason ] : [ sent&.replied_by_id, sent&.reply ]
      by == @user.id && words == text.to_s.strip && (file_ids.blank? || files_added?(lesson, file_ids))
    end

    def files_added?(lesson, file_ids)
      ids = Array(file_ids).map(&:to_s).compact_blank.uniq
      lesson.disagreement.present? && ids.any? && lesson.disagreement.files.where(uploaded_by: @user, id: ids).count == ids.size
    end

    private

    def answered?(asked, yes)
      asked.present? && asked.answered_by_id == @user.id && asked.status == (yes ? "accepted" : "declined")
    end
  end
end
