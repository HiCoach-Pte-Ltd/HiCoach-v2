module Push
  # The sender in tests. sent lists [device, message] for each push; answer makes the next pushes come
  # back with these Results instead of being sent.
  class Fake
    attr_reader :sent

    def initialize
      @sent = []
      @answers = []
    end

    def answer(*results)
      @answers.push(*results)
    end

    def deliver(device, message)
      @sent << [ device, message ]
      @answers.shift || Result.sent("projects/fake/messages/#{@sent.size}")
    end
  end
end
