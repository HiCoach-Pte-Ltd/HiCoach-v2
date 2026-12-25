module Coach
  # The set-up path's six steps and which are done (designs Setup-path and Home-new-coach: "Get set up,
  # 2 of 6 done"). The coach can skip any step and come back to it; a step is done by what the coach
  # has saved, so nothing is stored for it, apart from the Invite step when the coach has only shared
  # their booking page (invite_step_done_at).
  #
  # A coach who moved from the old app isn't new: the card is called "Finish your move", it also asks for the
  # bank account, which didn't move and is needed to withdraw. What stops bookings or payouts comes before the photo.
  class SetupProgress
    STEPS = %w[account sport rate hours photo_video invite].freeze
    MOVED_STEPS = %w[account sport rate hours bank_account photo_video invite].freeze
    TITLE = "Get set up".freeze
    MOVED_TITLE = "Finish your move".freeze

    def initialize(coach_profile)
      @coach = coach_profile
    end

    def call
      moved = @coach.moved_on
      keys = moved ? MOVED_STEPS : STEPS
      keys -= [ "bank_account" ] unless Payments.on?
      steps = keys.map { step(_1) }
      done = steps.count { _1[:done] }
      { title: moved ? MOVED_TITLE : TITLE,
        done_count: done, total: steps.size, label: "#{done} of #{steps.size} done", complete: done == steps.size,
        next_step: steps.find { !_1[:done] }&.fetch(:key), steps: steps, to_book: to_book }
    end

    TO_BOOK = {
      "sport" => [ "Add your sport so students can book", "your sport" ],
      "rate" => [ "Set your rate so students can book", "your rate" ],
      "hours" => [ "Set your hours so students can book", "your weekly hours" ]
    }.freeze

    # What is still missing before students can book on the coach's page (Requests::Book.open?); nil when they
    # can. step: the one to do now, in the order of the steps, so Home names one first step.
    def to_book
      missing = [ ("sport" if sports.empty?), ("rate" if sports.none?(&:hourly_rate_cents)),
                  ("hours" unless @coach.weekly_availabilities.exists?) ].compact
      return if missing.empty?

      { step: missing.first, title: TO_BOOK.fetch(missing.first).first,
        line: "Students can't book on this page yet. Still to add: #{missing.map { TO_BOOK.fetch(_1).last }.to_sentence}." }
    end

    # The coach shared their booking page from the Invite step.
    def invite_done!
      @coach.update!(invite_step_done_at: Time.current) unless @coach.invite_step_done_at
      call
    end

    # Whether the Invite step is done: the coach shared their page, or has a student or a lesson.
    def invited?
      @coach.invite_step_done_at.present? || @coach.invited_students.where.not(sent_at: nil).exists? || @coach.lesson_links.exists? ||
        @coach.coach_students.exists? || Lesson.where(coach_profile: @coach).exists?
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

    # Done with a photo: a coach may not want a video.
    def photo_video
      photo = @coach.photo_key.present? || @coach.photo_url.present?
      video = @coach.video_key.present?
      line = if photo && video then "Photo and video added"
      elsif photo then "Photo added. You can add a video at any time."
      elsif video then "Add your photo"
      else "What students see first"
      end
      [ "Photo and showcase video", line, photo ]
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

    # Where payouts go. Asked for only where HiCoach has its Airwallex keys, as on the Wallet tab.
    def bank_account
      account = BankAccountPage.account(@coach)
      [ "Bank account", account ? account[:line] : Wallet::BANK_NEEDED, !account.nil? ]
    end

    # Done once the coach has shared their booking page, sent someone their invitation, sent a lesson link
    # or has a student or a lesson. A student only added to the Invite list has heard nothing yet.
    def invite
      done = invited?
      waiting = done ? 0 : @coach.invited_students.current(Time.current).count
      line = waiting.zero? ? "Share your booking page" : "#{waiting} #{'student'.pluralize(waiting)} added, not sent yet"
      [ "Invite your students", line, done ]
    end

    def sports
      @sports ||= @coach.coach_sports.includes(:sport).sort_by(&:created_at)
    end
  end
end
