module Admin
  # The copy of somebody's data that staff send them when they ask for it (docs/requirements.md, "A copy of somebody's
  # data"): their details, their children, their lessons, their payments and the chat messages they wrote. A coach's holds
  # their public page, the lessons they taught, their earnings and their withdrawals too.
  #
  # It names nobody else, by building each line only from the fields listed here: no coach, student or other parent, no
  # other message of a chat, no note about anybody. A child is named only while the person is their parent. What the person
  # typed themselves is as they typed it, so staff read it before it is sent.
  class DataCopy
    PEOPLE = "Only staff named to approve payouts can make a copy of somebody's data.".freeze

    # title, the headings of its columns (nil: each row is a name and its value), its rows, and what it says when there are none.
    Section = Data.define(:title, :columns, :rows, :none)

    attr_reader :user, :now

    def self.make(user, by:, now:)
      raise Refused, PEOPLE unless StaffMember.approves_payouts?(by)

      new(user, now: now)
    end

    def initialize(user, now:)
      @user = user
      @now = now
      @coach = user.coach_profile
    end

    def sections = @sections ||= [ details, children, lessons, payments, *(coach_sections if @coach), messages ]

    private

    def details
      rows = [ [ "Name", user.name ], [ "Email", user.email ], [ "WhatsApp number", user.whatsapp_number ],
               [ "Joined", at(user.created_at) ], [ "Last used HiCoach", at(user.last_seen_at) ], [ "Account closed", at(user.closed_at) ],
               *user.payment_cards.order(:created_at).map { |card| [ "Card", "#{card.label}, expires #{format('%02d/%d', card.expiry_month, card.expiry_year)}" ] } ]
      Section.new("Your details", nil, rows.select { _1.last.present? }, nil)
    end

    def children
      Section.new("Your children", [ "Name", "Born" ], kids.map { [ _1.name, _1.birth_year ] }, "No children added.")
    end

    def lessons
      booked = ::Family.lessons(user).or(Lesson.where(learner_id: own_ids)).includes(:sport, :learner, :cancellation)
      places = ::Family.places(user).or(GroupClassPlace.where(learner_id: own_ids)).includes(:learner, group_class: :sport)
      rows = booked.map { [ _1.starts_at, _1.ends_at, who(_1.learner), _1.sport.name, state(_1) ] } +
             places.map { [ _1.group_class.starts_at, _1.group_class.ends_at, who(_1.learner), "#{_1.group_class.sport.name}, group class", class_state(_1) ] }
      Section.new("Your lessons", [ "When", "For", "Sport", "What became of it" ], timed(rows), "No lessons.")
    end

    def payments
      rows = StudentPayments.new(user).rows.map do |row|
        [ at(row.at), paid_for(row.record), Copy.money(row.cents), [ row.what, *row.card_refunds.sort_by(&:created_at).map { back(_1) } ].join(". "), row.card ]
      end
      Section.new("Your payments", [ "When", "What for", "Amount", "What happened", "Paid with" ], rows, "No payments.")
    end

    def coach_sections
      taught = Lesson.where(coach_profile: @coach).includes(:sport, :cancellation).map { [ _1.starts_at, _1.ends_at, _1.sport.name, state(_1) ] } +
               GroupClass.where(coach_profile: @coach).includes(:sport).map { [ _1.starts_at, _1.ends_at, "#{_1.sport.name}, group class", Reasons.class_state(_1, now) ] }
      [ coach_page,
        Section.new("Lessons you taught", [ "When", "Sport", "What became of it" ], timed(taught), "No lessons."),
        Section.new("Your earnings", [ "When", "What", "Amount" ],
                    CoachEarning.where(coach_profile: @coach).order(earned_at: :desc, id: :desc).map { [ at(_1.earned_at), EARNED.fetch(_1.source), Copy.signed_money(_1.amount_cents) ] },
                    "No earnings."),
        Section.new("Your withdrawals", [ "Asked for", "Amount", "What became of it" ],
                    Withdrawal.where(coach_profile: @coach).order(requested_at: :desc, id: :desc).map { [ at(_1.requested_at), Copy.money(_1.amount_cents), _1.status == "paid" ? "Paid" : "Not paid" ] },
                    "No withdrawals.") ]
    end

    def coach_page
      rows = [ [ "Address of your page", @coach.slug ], [ "About you", @coach.bio ], [ "Tags", @coach.tags.join(", ") ],
               *@coach.coach_sports.includes(:sport).map { [ _1.sport.name, _1.hourly_rate_cents && "#{Copy.money(_1.hourly_rate_cents)} an hour" ] },
               *@coach.bank_accounts.order(:created_at).map { [ "Bank account", _1.line ] } ]
      Section.new("Your coach page", nil, rows.select { _1.last.present? }, nil)
    end

    # Not a card (a lesson sent in the chat): HiCoach writes its words, and they can name the other side. Nor what a
    # staff member wrote as HiCoach.
    def messages
      written = Message.where(sender: user, sent_by: %w[coach student], card: nil).order(created_at: :desc, id: :desc)
      Section.new("Messages you wrote", [ "When", "What you wrote" ], written.pluck(:created_at, :body).map { |time, body| [ at(time), body ] }, "No messages.")
    end

    # What each of the coach's wallet lines is, in the coach's words.
    EARNED = {
      "lesson_charge" => "A lesson", "cancellation_charge" => "A cancelled lesson that was charged", "class_charge" => "A place in a group class",
      "class_month" => "A month of a weekly class", "package_upfront" => "A package paid upfront", "package_credit_used" => "A lesson from a package",
      "package_credit_expired" => "Package hours that expired", "package_paid_back" => "Package hours paid back to a student",
      "refund" => "Given back to a student", "refund_made_up" => "Paid by HiCoach, too much was given back",
      "chargeback" => "Taken back by a bank", "chargeback_returned" => "Returned after a bank's dispute",
      "promo_code" => "Paid by HiCoach for its promo code", "promo_code_returned" => "HiCoach's promo code, taken back"
    }.freeze
    private_constant :EARNED

    def kids = @kids ||= Learner.where(id: ::Family.child_ids(user)).order(:created_at, :id).to_a
    def own_ids = @own_ids ||= user.learners.ids

    # Theirs, or a child they are a parent of now. Else they paid for somebody who isn't.
    def who(learner)
      own_ids.include?(learner.id) || kids.include?(learner) ? learner.name : "Somebody else"
    end

    def timed(rows) = rows.sort_by(&:first).reverse.map { |from, to, *rest| [ "#{day(from)}, #{Copy.times(from, to)}", *rest ] }

    # Never the words somebody typed for a cancellation, nor that the other side's account was switched off.
    def state(lesson)
      reason = lesson.cancellation&.reason
      return "Cancelled: by HiCoach" if reason == "account_switched_off"

      [ Reasons.state(lesson), Reasons::CANCELLED[reason] ].compact.join(": ")
    end

    def class_state(place)
      return "Class cancelled" if place.group_class.status == "cancelled"

      place.status == "confirmed" ? "Had a place" : "Place given up, or never had"
    end

    def paid_for(record)
      case record
      when PackagePurchase then "Package: #{record.title}"
      when ClassMonth then "#{record.name} of a weekly class"
      else "#{record.noun.capitalize} on #{at(record.occasion.starts_at)}"
      end
    end

    def back(refund)
      amount = Copy.money(refund.amount_cents)
      return "#{amount} went back" if refund.done?

      refund.failed? ? "#{amount} was to go back, and didn't go through" : "#{amount} is on its way back"
    end

    def day(time) = "#{time.in_time_zone.strftime('%a')} #{Copy.day_year(time.in_time_zone.to_date)}"
    def at(time) = time && "#{day(time)}, #{Copy.time(time)}"
  end
end
