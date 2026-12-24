# "HiCoach is closed for a short while" (spec, "Closed for a short while"): for the night of the move from the old
# app, and for the hours after a serious fault. Staff who approve payouts switch it on and off (Admin::Pauses).
#
# While it is on:
# - Nothing new starts: no booking, class place, package, saved card or new account (STARTS). Package renewals and
#   places from a waiting list wait too (Packages::Renew, GroupClasses::GivePlaces).
# - Whoever pays for something booked that still waits for its hold may save a card, or it would be lost for want of one
#   (CARD, Student::CardPage#to_hold?; waits for Joshua, Q85). It is held as always: by the next run of the jobs, so not
#   while cards are stopped. What they owe isn't taken from the new card meanwhile either (stops_paying?).
# - What is booked goes on: it can be read, moved, cancelled, answered and written about, a payment under way is
#   finished, and Airwallex's messages are taken in.
# - sign_in_shut: nobody can sign in either.
# - cards_stopped: no card is held or charged for what is booked (PausesCards, TAKES). Holds of what is cancelled are let go.
# - Staff, and the emails staff name (let_in_emails), are let through all but cards_stopped's jobs.
#
# The admin panel and the health checks never ask here. Every address that changes something is in STARTS, in TAKES or
# in the list of test/integration/paused_test.rb, which fails on a new one until somebody decides.
module Paused
  LINE = "HiCoach is closed for a short while, so nothing was booked, bought or saved. Try again later.".freeze
  PAY_LINE = "HiCoach is closed for a short while, so nothing was paid. Try again later.".freeze
  SIGN_IN_LINE = "HiCoach is closed for a short while. You can sign in again once it is open.".freeze
  # On top of every page on hicoach.app.
  BANNER = "HiCoach is closed for a short while. You can see what is booked, but not book, buy or save a card.".freeze
  # The same for whoever may save a card meanwhile.
  CARD_BANNER = "HiCoach is closed for a short while. You can see what is booked and save a card for it, but not book or buy.".freeze
  CODE = "hicoach_closed".freeze

  # Raised where an account would be opened or made. It answers with the code of a switched-off account, because that is
  # the one the apps already on people's phones show the sentence of.
  class Refused < Identity::Access::Refused
    def initialize(message = SIGN_IN_LINE) = super
  end

  # What starts something new, by controller and action.
  STARTS = {
    "api/v1/student/profiles" => %w[create],
    "api/v1/student/bookings" => %w[create],
    "api/v1/student/coach_packages" => %w[pick],
    "api/v1/student/lesson_links" => %w[accept],
    "api/v1/student/group_classes" => %w[join wait],
    "api/v1/student/package_links" => %w[buy setup],
    "api/v1/student/packages" => %w[on],
    "api/v1/student/cards" => %w[setup],
    "api/v1/student/skipped_weeks" => %w[create],
    "api/v1/coach/profiles" => %w[create],
    "api/v1/coach/lessons" => %w[create],
    "api/v1/coach/lesson_links" => %w[create],
    "api/v1/coach/package_links" => %w[create],
    "api/v1/coach/conversation_messages" => %w[lesson_card],
    "web/booking_pages" => %w[create package],
    "web/lesson_links" => %w[confirm],
    "web/group_classes" => %w[join wait],
    "web/package_links" => %w[buy setup paynow],
    "web/package_renewals" => %w[on],
    "web/cards" => %w[setup],
    "web/skipped_weeks" => %w[create]
  }.freeze

  # What takes or holds money for something already booked, with the person there: refused only while cards are stopped.
  TAKES = {
    "api/v1/student/cards" => %w[pay],
    "api/v1/student/payments" => %w[setup],
    "web/cards" => %w[pay],
    "web/payments" => %w[setup]
  }.freeze

  # Saving a card, one of STARTS.
  CARD = { "api/v1/student/cards" => %w[setup], "web/cards" => %w[setup] }.freeze

  # What a page on hicoach.app says at its top, or nil: open, or this person is let in.
  def self.banner(user)
    pause = standing
    return if pause.nil? || lets_in?(pause, user&.email)

    return pause.sign_in_shut ? SIGN_IN_LINE : BANNER if user.nil?

    needs_card?(user) ? CARD_BANNER : BANNER
  end

  def self.standing = Pause.standing.first
  def self.on? = Pause.standing.exists?
  def self.cards_stopped? = Pause.standing.exists?(cards_stopped: true)
  # Or they were after this time: what waited may not have been held and charged yet.
  def self.cards_stopped_since?(time) = Pause.where(cards_stopped: true).where("ended_at IS NULL OR ended_at > ?", time).exists?

  # Whether this person couldn't pay or approve anything at that time, because staff had stopped the cards.
  # Not for a time still to come: the cards may be let go on before it.
  def self.stopped_paying_at?(time, user)
    return false if time > Time.current

    Pause.where(cards_stopped: true, started_at: ..time).where("ended_at IS NULL OR ended_at > ?", time).any? { !lets_in?(_1, user&.email) }
  end

  # Whether this request is refused. The block gives who is signed in, and is asked only when it matters.
  def self.refuses?(controller, action)
    starts = STARTS[controller]&.include?(action)
    return false unless starts || TAKES[controller]&.include?(action)

    pause = standing
    return false unless pause && (starts || pause.cards_stopped)

    user = yield
    !lets_in?(pause, user&.email) && !(CARD[controller]&.include?(action) && needs_card?(user))
  end

  # What a refused request is answered with.
  def self.line(controller, action) = TAKES[controller]&.include?(action) ? PAY_LINE : LINE

  # What this person would be refused now, so that no page or screen offers it: paying or approving something booked or
  # owed, saving a card, and buying a package.
  def self.stops_paying?(user) = refuses?("web/cards", "pay") { user }
  def self.stops_saving?(user) = refuses?("web/cards", "setup") { user }
  def self.stops_buying?(user) = refuses?("web/package_links", "buy") { user }

  # Before anybody is signed in.
  def self.check_sign_in!(user)
    pause = standing
    raise Refused if pause&.sign_in_shut && !lets_in?(pause, user.email)
  end

  # Before an account is made for somebody new.
  def self.check_new_account!(email)
    pause = standing
    raise Refused, LINE if pause && !lets_in?(pause, email)
  end

  def self.lets_in?(pause, email)
    email = email.to_s.strip.downcase
    email.present? && (pause.let_in_emails.include?(email) || StaffMember.active.exists?(email: email))
  end

  def self.needs_card?(user) = user.present? && Payments.on? && Student::CardPage.new(user, now: Time.current).to_hold?
  private_class_method :lets_in?, :needs_card?
end
