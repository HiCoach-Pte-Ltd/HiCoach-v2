module Api
  module V1
    module Coach
      # Base for the coach endpoints: coach role required, and a coach login with no profile yet gets 404.
      class CoachController < BaseController
        include SentAgainOnce

        # Starts of uploads, messages to students and reports of a chat: as many a minute from one login as a student's.
        def self.limit_sends(only:)
          rate_limit to: ::Web::BaseController::REQUESTS_A_MINUTE, within: 1.minute, by: -> { current_user.id },
                     with: -> { render_error(:too_many_requests, "slow_down", Copy.refusal("slow_down")) }, only: only
        end

        # Addresses that may ask Google how far a lesson's place is, counted together for one login, and only when a place was
        # picked. New lesson asks at every change of its form: a coach who books 40 lessons in ten minutes, looking at 8
        # things for each, sends 36 a minute and 360 in all. Recommended: Claude's choice, 25 Dec 2026.
        DISTANCES_A_MINUTE = 100
        DISTANCES_A_DAY = 1_500

        def self.limit_distances(only:)
          { DISTANCES_A_MINUTE => 1.minute, DISTANCES_A_DAY => 1.day }.each do |most, time|
            rate_limit to: most, within: time, scope: "distances", name: most.to_s, by: -> { current_user.id },
                       with: -> { render_error(:too_many_requests, "slow_down", Copy.refusal(time > 1.hour ? "slow_down_today" : "slow_down")) },
                       only: only, if: -> { params[:place_id].present? }
          end
        end

        before_action :authenticate_user!
        before_action -> { require_role!("coach") }
        before_action :require_coach_profile!

        private

        attr_reader :coach_profile

        # The answer to accepting or declining a request: the Requests screen as it now stands, its
        # count, and the learners whose requests were declined because the coach took their time.
        # extra: more fields for one kind of answer (a series' skipped_dates and ends_line).
        def render_requests_after_answer(declined_names, **extra)
          render json: ::Coach::Requests.new(coach_profile).call.merge(
            requests_waiting: ::Coach::Requests.waiting_count(coach_profile), declined_names: declined_names, **extra
          )
        end

        def sent_again = @sent_again ||= ::Coach::SentAgain.new(coach_profile)

        def require_coach_profile!
          @coach_profile = current_user.coach_profile
          render_error(:not_found, "not_found", "Finish setting up your coach profile first.") unless @coach_profile
        end
      end
    end
  end
end
