module Identity
  # Keeps the answer "I'm a student or parent", so a new person is asked only once, on any phone. Calling
  # it for someone who is already a student or parent changes nothing.
  module BecomeStudent
    def self.call(user)
      user.with_lock { user.update!(roles: user.roles + [ "student" ]) unless Sides.student?(user) }
    end
  end
end
