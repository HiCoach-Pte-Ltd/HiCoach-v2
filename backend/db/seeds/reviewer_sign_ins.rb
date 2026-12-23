require_relative "sample_world"

# The two sign-ins the App Store's and Google Play's reviewers use (docs/deploy/joshua-steps.md, O): Coach Sample, with
# a few lessons, a request to answer and a package on sale, and Student Sample, who has those lessons and a chat with
# that coach. Made on the live server, with bin/rails reviewers:reset (lib/tasks/reviewers.rake).
#
# Nothing is sent to anyone: it runs under Quiet.muted, and mail to these two addresses never leaves (Emails.sample?).
# The coach isn't in Find a coach. The lessons are paid with sample credit no one bought, so no card is needed, none is
# charged and the coach earns nothing.
module ReviewerSignIns
  COACH = "coach#{Emails::REVIEWERS}".freeze
  STUDENT = "student#{Emails::REVIEWERS}".freeze
  # The app asks for a number before anything else. These are from the block kept for made-up people (555-0100 to
  # 555-0199), so the WhatsApp button never opens a stranger's chat.
  COACH_NUMBER = "+12025550143".freeze
  STUDENT_NUMBER = "+12025550144".freeze
  RATE_CENTS = 8000
  PLACE = "Kallang Tennis Centre".freeze
  # Days from today, at 10:00 am, with the lesson's status. A review can come weeks after the app is sent in, and a
  # request ends an hour before its lesson: for a month there is always a lesson ahead and a request to answer.
  LESSONS = { -9 => "completed", -2 => "completed", 3 => "confirmed", 5 => "waiting_for_coach", 7 => "confirmed", 10 => "confirmed",
              17 => "confirmed", 19 => "waiting_for_coach", 24 => "confirmed", 31 => "confirmed", 33 => "waiting_for_coach", 38 => "confirmed" }.freeze
  # Days from today: lessons the coach has sent in the chat, each with a Confirm button. Credit pays, so a reviewer
  # whose card isn't taken can still book one to the end. One for each store, open for as long as the lessons above.
  SENT = [ 36, 37 ].freeze
  # Two hours more than the lessons take, so the coach can add a lesson paid with it, or Student Sample can ask for
  # one: they have no card, and a lesson that credit covers needs none.
  CREDIT_HOURS = LESSONS.size + SENT.size + 2
  # [who wrote, minutes ago, what]
  CHAT = [ [ :student, 95, "Hi, should I bring my own racket for the next lesson?" ],
           [ :coach, 80, "Yes please, and a bottle of water. I bring the balls." ],
           [ :student, 75, "Great, see you on court." ] ].freeze
  # Rows that stand for real money. A reviewer who paid with a real card has some, and those are never deleted.
  MONEY = %w[card_payments package_purchases coach_earnings withdrawals unpaid_charges coach_bank_accounts payment_cards].freeze

  class Refused < StandardError; end

  # Makes both, or puts both back as new with these passwords. All of it is saved, or none of it.
  def self.reset!(coach_password:, student_password:, now: Time.current)
    check_passwords!(coach_password, student_password)
    Import::V1::Quiet.muted do
      ActiveRecord::Base.transaction do
        clear!
        make(coach_password, student_password, now)
      end
    end
  end

  def self.check_passwords!(coach, student)
    min = Identity::PasswordReset::PASSWORD_MIN
    if [ coach, student ].any? { _1.to_s.length < min }
      raise Refused, "Set REVIEW_COACH_PASSWORD and REVIEW_STUDENT_PASSWORD, each #{min} characters or more. Nothing was changed."
    end
    raise Refused, "Use two different passwords. Nothing was changed." if coach == student
  end

  # Only these two people and what is theirs alone.
  def self.clear!
    ids = User.where(email: [ COACH, STUDENT ]).ids
    pointing_at = SampleWorld.links_into
    # A learner doesn't go with the login by itself: the lessons point at it.
    learners = Learner.where(user_id: ids).ids
    theirs = Hash.new { |all, table| all[table] = [] }
    gather("users", ids, pointing_at, theirs)
    gather("learners", learners, pointing_at, theirs)
    check_theirs!(theirs, ids, pointing_at)
    SampleWorld.purge!("learners", learners, pointing_at)
    SampleWorld.purge!("users", ids, pointing_at)
  end

  # What SampleWorld.purge! would delete, by table.
  def self.gather(table, ids, pointing_at, found)
    fresh = ids - found[table]
    return if fresh.empty?

    found[table] += fresh
    pointing_at.fetch(table, []).each { |from, column| gather(from, SampleWorld.rows_of(from).where(column => fresh).ids, pointing_at, found) }
  end

  def self.check_theirs!(theirs, ids, pointing_at)
    paid = MONEY.select { theirs[_1].any? }
    raise Refused, "Real money or a real card is on these sign-ins (#{paid.join(', ')}). Nothing was changed: tell Claude." if paid.any?

    shared = pointing_at.fetch("users").select do |table, column|
      theirs[table].any? && SampleWorld.rows_of(table).where(id: theirs[table]).where.not(column => [ nil, *ids ]).exists?
    end
    return if shared.empty?

    raise Refused, "Somebody else has something with these sign-ins (#{shared.map(&:first).uniq.join(', ')}). Nothing was changed: tell Claude."
  end

  def self.make(coach_password, student_password, now)
    coach_user = User.create!(name: "Coach Sample", email: COACH, roles: %w[coach], password: coach_password,
                              whatsapp_number: COACH_NUMBER)
    student = User.create!(name: "Student Sample", email: STUDENT, roles: %w[student], password: student_password,
                           whatsapp_number: STUDENT_NUMBER)
    learner = Learner.create!(name: student.name, user: student)
    tennis = Sport.find_by("lower(name) = ?", "tennis") || Sport.create!(name: "Tennis")

    coach = CoachProfile.create!(user: coach_user, in_find_a_coach: false)
    CoachSport.create!(coach_profile: coach, sport: tennis, hourly_rate_cents: RATE_CENTS)
    Package.create!(coach_profile: coach, sport: tennis, hours: 10, price_cents: 75_000)
    (1..7).each { WeeklyAvailability.create!(coach_profile: coach, weekday: _1, start_minute: 8 * 60, end_minute: 20 * 60) }

    today = now.in_time_zone.to_date
    CoachStudent.create!(coach_profile: coach, payer: student, learner: learner, joined_on: today - 9)
    CreditBatch.create!(payer: student, coach_profile: coach, sport: tennis, source: "moved", minutes: CREDIT_HOURS * 60,
                        added_at: now - 10.days, expires_on: today + 52.weeks)
    LESSONS.each { |days, status| lesson(coach, tennis, learner, (today + days).in_time_zone + 10.hours, status) }
    chat = chat(coach, student, now)
    SENT.each_with_index { |days, i| sent(chat, tennis, learner, (today + days).in_time_zone + 10.hours, now - (70 - i).minutes) }
  end

  # Saved as booked first, so its credit is reserved, then as taught, so that credit is used (Credits::Settle).
  def self.lesson(coach, sport, learner, starts, status, via: "student_booking")
    lesson = Lesson.create!(coach_profile: coach, sport: sport, learner: learner, payer: learner.user, starts_at: starts, ends_at: starts + 1.hour,
                            status: status == "completed" ? "confirmed" : status, created_via: via, rate_cents: RATE_CENTS,
                            cancellation_window_hours: coach.cancellation_window_hours, location_name: PLACE)
    lesson.update!(status: status) if lesson.status != status
    lesson
  end

  # A lesson the coach sends in the chat, as Chat::LessonCard does.
  def self.sent(chat, sport, learner, starts, at)
    coach = chat.coach_profile
    link = LessonLink.create!(coach_profile: coach, place_chosen_by: "coach", for_child: false,
                              lesson: lesson(coach, sport, learner, starts, "waiting_for_student", via: "payment_link"))
    Chat::Post.new(chat, sender: coach.user, as: "coach", text: Chat::Cards.preview("lesson", link: link, now: at),
                         card: "lesson", lesson_link: link, now: at).call
  end

  def self.chat(coach, student, now)
    chat = Conversation.create!(coach_profile: coach, person: student)
    CHAT.each do |as, minutes, text|
      Chat::Post.new(chat, sender: as == :coach ? coach.user : student, as: as.to_s, text: text, now: now - minutes.minutes).call
    end
    chat
  end
end
