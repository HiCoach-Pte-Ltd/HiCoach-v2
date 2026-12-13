module Push
  # The sender when no Firebase project is set (development, and the test site until Joshua's step):
  # nothing leaves the server, and the try is recorded as "recorded only", so the admin panel shows
  # what would have been sent.
  class Recorder
    def deliver(_device, _message)
      Result.new(outcome: "recorded_only", answer: nil, gone: false, again: false)
    end
  end
end
