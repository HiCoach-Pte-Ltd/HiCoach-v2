module Admin
  # An old student signed in with an email the old app didn't know, so they have a second, empty account, and their lessons
  # and credit are on the first (P49). No lesson, credit or money is moved from one to the other: the first account takes
  # over the second one's email and sign-in, and the second is closed. Every amount stays on the row it is on.
  #
  #   start!   somebody who approves payouts names the second account. A code goes to the first account's email
  #   (code)   the student types it on hicoach.app, signed in to the second account (Identity::OldAccountCode). So one
  #            person holds both
  #   move!    somebody who approves payouts finishes it. Everything is looked at again first
  #
  # Refused when the second account has anything of its own: that is two histories, and a person decides.
  # Built as recommended; it waits for Joshua's yes.
  module OldAccounts
    # What makes the second account not empty, as staff read it.
    OWN = {
      "a coach's page" => %w[coach_profiles.user_id],
      "a place on the staff list" => %w[staff_members.user_id],
      "a lesson, a weekly lesson or a lesson link" => %w[lessons.payer_id lessons.learner_id recurring_series.payer_id recurring_series.learner_id
                                                          lesson_links.claimed_by_id lesson_events.user_id],
      "a class" => %w[group_class_places.payer_id group_class_places.learner_id group_class_members.payer_id group_class_members.learner_id
                      group_class_waits.payer_id group_class_waits.learner_id class_months.payer_id class_months.learner_id
                      group_classes.started_by_id group_class_series.started_by_id],
      "credit or a package" => %w[credit_batches.payer_id package_purchases.payer_id package_links.payer_id package_links.learner_id package_links.claimed_by_id],
      "a payment or a promo code" => %w[card_payments.payer_id unpaid_charges.payer_id promo_code_uses.user_id],
      "a child or another parent" => %w[guardian_links.parent_id guardian_links.learner_id guardian_links.invited_by_id
                                        parent_invites.learner_id parent_invites.invited_by_id parent_invites.used_by_id],
      "a coach or a chat" => %w[coach_students.payer_id coach_students.learner_id student_notes.learner_id conversations.person_id messages.sender_id],
      "a review or a report" => %w[reviews.author_id review_moderations.author_id review_reports.reporter_id chat_reports.reporter_id profile_reports.reporter_id],
      "a holiday" => %w[student_holidays.learner_id],
      "a stop on booking" => %w[booking_stops.user_id]
    }.freeze
    SWITCHED_OFF = "a time it was switched off".freeze
    # What it may have, and what becomes of it: closing ends it, or it goes with the account's own record.
    LEFT = %w[allowlisted_jwts.user_id push_devices.user_id push_messages.user_id notifications.user_id reminders.user_id security_events.user_id
              apple_links.user_id payment_cards.user_id favourites.user_id calendar_connections.user_id calendar_busy_blocks.user_id
              account_switches.user_id group_class_hidings.learner_id learners.user_id account_joins.first_id account_joins.second_id].freeze

    def self.start!(first, email:, by:, now:)
      approver!(by)
      second = ::Identity::Access.by_email(email) or
        raise Refused.new("No account has that email. The student signs in with it once first.", field: :email)

      join = AccountJoin.transaction do
        lock(first, second)
        check!(first, second)
        AccountJoin.open.where(first: first).or(AccountJoin.open.where(second: second)).update_all(stopped_at: now, ended_by_id: by.id)
        AccountJoin.create!(first: first, second: second, started_by: by, created_at: now)
      end
      ::Identity::OldAccountCode.ask(join)
      join
    end

    def self.stop!(join, by:, now:)
      approver!(by)
      join.with_lock do
        raise Refused, "This is over already." unless open?(join)

        join.update!(stopped_at: now, ended_by: by)
      end
    end

    def self.move!(join, by:, now:)
      approver!(by)
      first, second = join.first, join.second
      old_email = first.email
      AccountJoin.transaction do
        lock(first, second)
        join.lock!
        raise Refused, "This is over already. Start again." unless open?(join)
        raise Refused, "The student hasn't typed the code yet." unless join.code_ok_at

        check!(first, second)
        take_over(first, second, now)
        # An account that was joined to the second one earlier says where the lessons are now too.
        AccountJoin.moved.where(first: second).update_all(first_id: first.id)
        join.update!(moved_at: now, ended_by: by)
      end
      # Outside the lock, as a closing does it: a card the second account saved is removed at Airwallex, now or by the hourly sweep.
      [ first, second ].each { |user| attempt(user) { Chat::Live.cut(user) } }
      calendar = leave_calendar(first, now)
      ::Identity::CloseAccount.new(second, now: now).delete_outside
      if Emails.on? && !Emails.sample?(first)
        OldAccountMailer.moved(old_email, first.name).deliver_later
        OldAccountMailer.arrived(first.email, first.name, calendar).deliver_later
      end
      join
    end

    # Why these two can't be joined, or nothing.
    def self.check!(first, second)
      raise Refused.new("That is this account's own email.", field: :email) if first == second
      [ first, second ].each do |user|
        raise Refused.new("#{user.email} is #{::Identity::Access.shut_how(user)}, so it can't be joined.", field: :email) if ::Identity::Access.refused?(user)
      end
      raise Refused, "Only a student's or a parent's account can be moved, and #{first.name}'s is a coach's or staff's." if StaffMember.active_user?(first) || first.coach_profile
      raise Refused.new("#{second.email} is on the staff list.", field: :email) if StaffMember.active.exists?(email: second.email)

      own = own_things(second)
      return if own.empty?

      raise Refused.new("#{second.email} isn't empty: it has #{own.to_sentence(two_words_connector: ', and ', last_word_connector: ', and ')}. Ask Joshua.", field: :email)
    end

    def self.own_things(user)
      learners = user.learners.ids
      own = OWN.filter_map do |what, columns|
        what if columns.any? do |column|
          table, name = column.split(".")
          table.classify.constantize.exists?(name => name == "learner_id" ? learners : user.id)
        end
      end
      # Not a corrected name, say, which is on the same list.
      own << SWITCHED_OFF if user.account_switches.exists?(action: %w[switched_off removed])
      own
    end

    # The first account opens with the second one's email and ways in, and with nothing else: a Google or Apple sign-in or a
    # password it had before no longer opens it. The second keeps the old email and the old Google and Apple ids: whoever
    # signs in with those reads which way opens the account now (Identity::Access.sentence), and gets no third one.
    def self.take_over(first, second, now)
      old_email, new_email = first.email, second.email
      ways = second.attributes.slice("encrypted_password", "google_uid", "apple_uid").symbolize_keys
      earlier = first.attributes.slice("google_uid", "apple_uid", "v1_google_uid", "v1_apple_uid").symbolize_keys
      number = first.whatsapp_number.presence || second.whatsapp_number
      # Apple's token goes with the sign-in it is for. The first one's old token is ended at Apple as the second account closes.
      theirs, old = [ second, first ].map { AppleLink.where(user: _1).map(&:attributes) }
      AppleLink.where(user: [ first, second ]).delete_all
      [ [ theirs, first ], [ old, second ] ].each { |links, user| links.each { AppleLink.insert!(_1.merge("user_id" => user.id)) } }
      # Out of the way first: no two accounts may hold one email or one Google or Apple sign-in, not even for a moment.
      second.update_columns(email: "#{second.id}@moving.invalid", encrypted_password: nil, google_uid: nil, apple_uid: nil)
      first.update_columns(email: new_email, **ways, v1_google_uid: nil, v1_apple_uid: nil, whatsapp_number: number, sign_ins_ended_at: now, updated_at: now,
                           inactive_told_at: nil) # That warning went to the old email (Identity::Inactive).
      first.allowlisted_jwts.delete_all
      second.update_columns(email: old_email, **earlier)
      ::Identity::Access.shut!(second, :closed_at, now: now)
    end

    def self.open?(join) = AccountJoin.open.exists?(id: join.id)

    # Always in the same order, so two of these can't wait for each other.
    def self.lock(*users)
      User.where(id: users).order(:id).lock.load
      users.each(&:reload)
    end

    def self.approver!(by)
      raise Refused, "Only somebody who approves payouts can move an account." unless StaffMember.approves_payouts?(by)
    end

    # The Google Calendar was connected by the earlier sign-in, maybe at somebody's work, so no lesson goes into it any more,
    # whatever Google answers (as Identity::CloseAccount). Whether there was one.
    def self.leave_calendar(user, now)
      return false if user.calendar_connections.google.none?

      attempt(user) { GoogleCalendar::Disconnect.new(user).call(now: now) }
      attempt(user) { user.calendar_connections.google.destroy_all }
      true
    end

    # What follows once the account has moved: a failure is reported, and the rest is still done.
    def self.attempt(user)
      yield
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { moved_account: "User #{user.id}" })
    end
    private_class_method :check!, :take_over, :open?, :lock, :approver!, :leave_calendar, :attempt
  end
end
