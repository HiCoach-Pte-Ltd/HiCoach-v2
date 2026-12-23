module Student
  # What hicoach.app says about hearing the coach's answer, after something is sent (Recommended: Claude's choice,
  # 23 Dec 2026). An answer is told by a push alone, so with no phone for it to reach (Push.phones), "You'll be
  # told" isn't true: the page says where the answer shows, and what tells them at once.
  module AnswerLine
    GET_APP = "get the HiCoach app".freeze

    # phone: a phone of theirs can receive notices. The app has its own list of notices, so there it is always true.
    # at: where the answer shows.
    def self.words(coach, phone:, at: "here")
      return "You'll be told when #{coach} answers." if phone

      "#{coach}'s answer shows #{at}. To be told at once, #{GET_APP}."
    end

    # While a request waits: someone else may be confirmed for the time first.
    def self.time_taken(phone:)
      "If someone else is confirmed for this time first, #{phone ? "you'll be told and" : 'this page says so and you'} can pick another time."
    end
  end
end
