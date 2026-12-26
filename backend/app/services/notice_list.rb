# The list of notices in both apps (slice 8, piece 12; spec, "Slice 8's choices"): a login's notices of
# the last 90 days, newest first, 30 to a page, each with the words and the address its push has
# (Push::Words) on the side it is for, and whether it is read; and how many are unread, for the bell.
# docs/data-retention.md keeps notices 90 days so that "only recent ones are shown". Chat messages
# aren't notices, so they aren't here; lesson_cancelled_account_off, never pushed, is.
class NoticeList
  PER_PAGE = 30
  SHOWN_FOR = 90.days

  # A notice whose words are gone (what it was about was deleted since, or its words fail on it) keeps
  # its row, with the words it was sent with, and opens Home on its side: leaving it out would make the
  # bell's number count a row nobody can see. An older row that kept no words has these.
  GONE_TITLE = "This has changed".freeze
  GONE_BODY = "What this notification said is no longer up to date.".freeze
  HOMES = { "coach" => "/home", "student" => "/my/home" }.freeze

  def self.recent(user, now: Time.current)
    Notification.where(user_id: user.id).where(created_at: (now - SHOWN_FOR)..)
  end

  def self.unread(user, now: Time.current) = recent(user, now: now).where(read_at: nil).count

  # A mark that changes with each new notice for the login, for an app without push (either app in a
  # browser) to know that something happened. Not with one being read. The count is in it because a
  # notice can be saved after a newer one. A digest, so it says neither how many there are nor when.
  # The daily clearing of old notices changes it too, which costs the app one more read.
  def self.mark(user)
    count, latest = Notification.where(user_id: user.id).pick(Arel.star.count, Notification.arel_table[:created_at].maximum)
    Digest::SHA256.hexdigest([ user.id, count, latest&.iso8601(6) ].join(":")).first(32)
  end

  # Marks one of the login's recent notices read; nil when it isn't one. Sent twice, it stays read
  # from the first time.
  def self.read(user, id, now: Time.current)
    notification = recent(user, now: now).find_by(id: id) or return
    Notification.where(id: notification.id, read_at: nil).update_all(read_at: now, updated_at: now)
    GroupClasses::GivePlaces.notice_reached(notification, now: now)
    notification
  end

  # The coach has answered a request: its own notice is read, so the bell doesn't count what is done. record: the
  # lesson or weekly lesson asked for. since: when a request to move was sent, as a lesson can have had earlier ones.
  def self.answered(coach_profile, kind, record, now:, since: nil)
    Notification.where(user_id: coach_profile.user_id, kind: kind, read_at: nil, created_at: since..,
                       (record.is_a?(Lesson) ? :lesson_id : :recurring_series_id) => record.id)
                .update_all(read_at: now, updated_at: now)
  end

  # 90 days at 30 a page is far less than this; a larger page, or one that isn't a whole number
  # ("abc", page[]=1), reads as the nearest page there is, never a fault.
  MAX_PAGE = 1000

  # What the words read on every row, loaded for the page at once. A class (by the id in a notice's
  # data) and the few records one kind reads (a report, a request to move) are still read row by row.
  PRELOAD = [ { user: { guardian_links: :learner } }, { lesson: [ :learner, :booking_times, :cancellation, { card_payments: :left_over_payment, coach_profile: :user } ] },
              { recurring_series: [ :learner, { coach_profile: :user } ] }, { coach_holiday: { coach_profile: :user } } ].freeze

  def initialize(user, page: 1, now: Time.current)
    @user = user
    @page = (Integer(page.to_s, exception: false) || 1).clamp(1, MAX_PAGE)
    @now = now
  end

  def call
    # One more than a page, to know whether there is a next page.
    # shortcut: offset pages, so a notice recorded between two pages repeats a row on the next one, and
    # one passing 90 days in between skips one; move to a cursor (created_at and id of the last row
    # shown) if people page far enough for that to matter.
    found = self.class.recent(@user, now: @now).includes(*PRELOAD)
                .order(created_at: :desc, id: :desc).offset((@page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
    { notifications: found.first(PER_PAGE).map { item(_1) }, next_page: (@page + 1 if found.size > PER_PAGE),
      unread: self.class.unread(@user, now: @now) }
  end

  private

  def item(notification)
    side, message = worded(notification)
    title, body, address = message ? [ message.title, message.body, message.address ] : gone(notification, side)
    { id: notification.id, recorded_at: notification.created_at.in_time_zone.iso8601, when: Chat::Labels.short(notification.created_at, @now),
      title: title, body: body, address: address, side: side, read: notification.read_at.present? }
  end

  def gone(notification, side)
    said = notification.title ? [ notification.title, notification.body ] : [ GONE_TITLE, GONE_BODY ]
    [ *said, HOMES.fetch(side) ]
  end

  # [side, message]; the message is nil when the words are gone.
  def worded(notification)
    words = Push::Words.new(notification)
    side = words.side
    [ side, words.message ]
  rescue StandardError => e
    # One notice whose words fail must not take the whole list down, but the fault is still reported.
    Rails.error.report(e, handled: true, context: { notification_id: notification.id, kind: notification.kind })
    [ side || notification.side || "student", nil ]
  end
end
