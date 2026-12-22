module Coach
  # The set-up path's six steps and which are done (designs Setup-path and Home-new-coach: "Get set up,
  # 2 of 6 done"). The coach can skip any step and come back to it; a step is done by what the coach
  # has saved, so nothing is stored for it, apart from the Invite step when the coach has only shared
  # their booking page (invite_step_done_at).
  #
  # The photo step is done by the photo until the showcase video can be uploaded (the next piece).
  class SetupProgress
    STEPS = %w[account sport photo_video rate hours invite].freeze

    def initialize(coach_profile)
      @coach = coach_profile
    end

    def call
      steps = STEPS.map { step(_1) }
      done = steps.count { _1[:done] }
      { done_count: done, total: STEPS.size, label: "#{done} of #{STEPS.size} done", complete: done == STEPS.size,
        next_step: steps.find { !_1[:done] }&.fetch(:key), steps: steps, to_book: to_book }
    end

    TO_BOOK = {
      "sport" => [ "Add your sport so students can book", "your sport" ],
      "rate" => [ "Set your rate so students can book", "your rate" ],
      "hours" => [ "Set your hours so students can book", "your weekly hours" ]
    }.freeze

    # What is still missing before students can book on the coach's page (Requests::Book.open?); nil when they
    # can. step: the one to do now, the weekly hours before the others, as Home has always asked on day one.
    def to_book
      missing = [ ("sport" if sports.empty?), ("rate" if sports.none?(&:hourly_rate_cents)),
                  ("hours" unless @coach.weekly_availabilities.exists?) ].compact
      return if missing.empty?

      step = missing.include?("hours") ? "hours" : missing.first
      { step: step, title: TO_BOOK.fetch(step).first,
        line: "Students can't book on this page yet. Still to add: #{missing.map { TO_BOOK.fetch(_1).last }.to_sentence}." }
    end

    # The coach shared their booking page from the Invite step.
    def invite_done!
      @coach.update!(invite_step_done_at: Time.current) unless @coach.invite_step_done_at
      call
    end

    private

    def step(key)
      title, line, done = send(key)
      { key: key, title: title, line: line, done: done }
    end

    def account
      user = @coach.user
      way = if user.google_uid then "Google"
      elsif user.apple_uid then "Apple"
      end
      [ "Account", way ? "Signed in with #{way}" : "Signed in with email", true ]
    end

    def sport
      names = sports.map { _1.sport.name }
      [ "Sport", names.any? ? names.join(", ") : "What you teach", names.any? ]
    end

    # Done with a photo and a video.
    def photo_video
      photo = @coach.photo_key.present? || @coach.photo_url.present?
      video = @coach.video_key.present?
      line = if photo && video then "Photo and video added"
      elsif photo then "Add your showcase video"
      elsif video then "Add your photo"
      else "What students see first"
      end
      [ "Photo and showcase video", line, photo && video ]
    end

    # Done once every sport the coach teaches has a rate.
    def rate
      rates = sports.map(&:hourly_rate_cents)
      done = rates.any? && rates.all?
      return [ "Rate and packages", "What a lesson costs, and packages if you sell them", false ] unless done

      packages = @coach.packages.kept.count
      line = rates.uniq.map { "#{Copy.money(_1)} an hour" }.join(", ")
      [ "Rate and packages", packages.zero? ? line : "#{line} · #{packages} #{'package'.pluralize(packages)}", true ]
    end

    def hours
      days = @coach.weekly_availabilities.distinct.order(:weekday).pluck(:weekday)
      line = case days.size
      when 0 then "When students can book you"
      when 7 then "Every day"
      else days.map { WeeklyHours::WEEKDAYS[_1 - 1] }.join(", ")
      end
      [ "Weekly hours", line, days.any? ]
    end

    # Done once the coach has shared their booking page, invited someone, sent a lesson link or has a
    # student or a lesson.
    def invite
      done = @coach.invite_step_done_at.present? || @coach.invited_students.exists? || @coach.lesson_links.exists? ||
             @coach.coach_students.exists? || Lesson.where(coach_profile: @coach).exists?
      [ "Invite your students", "Share your booking page", done ]
    end

    def sports
      @sports ||= @coach.coach_sports.includes(:sport).sort_by(&:created_at)
    end
  end
end
