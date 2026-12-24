module Api
  module V1
    module Student
      # Base for the student endpoints. Any signed-in login may ask: what it sees is what it pays for and its
      # children's (Family), which for a stranger or a coach is nothing. The limit is the website's
      # (Web::BaseController), counted for each login.
      class StudentController < BaseController
        include ActionController::RateLimiting
        include SentAgainOnce

        before_action :authenticate_user!
        rate_limit to: ::Web::BaseController::REQUESTS_A_MINUTE, within: 1.minute, by: -> { [ current_user.id, rate_count ].compact.join(":") },
                   with: -> { render_error(:too_many_requests, "slow_down", Copy.refusal("slow_down")) }, store: Rails.cache,
                   unless: :live_request?

        # A parent removed as they changed something of a child's lesson.
        rescue_from(::Family::NotTheirs) { |e| render_error :conflict, e.code, e.message }

        private

        # An action counted on its own, as the website counts it; nil for the controller's one count.
        def rate_count = nil

        # An action an open screen repeats on each live signal, which its controller counts on its own limit.
        def live_request? = false

        def sent_again = @sent_again ||= ::Student::SentAgain.new(current_user)

        def not_found(sentence = "lesson_not_yours") = render_error(:not_found, "not_found", Copy.refusal(sentence))
      end
    end
  end
end
