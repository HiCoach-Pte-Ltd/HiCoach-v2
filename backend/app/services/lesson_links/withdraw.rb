module LessonLinks
  # A link no one has claimed, inside a holiday's dates: taken back with no one to tell but someone
  # whose card was charged early for it, which Close does (Holidays::Set). Call it inside CoachLock.with.
  module Withdraw
    def self.call(lesson, now:)
      return [] unless lesson.status == "waiting_for_student"

      Close.call(lesson, kind: "link_withdrawn", now: now)
    end
  end
end
