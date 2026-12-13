# The list of notices in both apps (slice 8, piece 12; spec, "Slice 8's choices"): a login's notices of
# the last 90 days, newest first, 30 to a page, each with the words and the address its push has
# (Push::Words) on the side it is for, and whether it is read; and how many are unread, for the bell.
# docs/data-retention.md keeps notices 90 days so that "only recent ones are shown". Chat messages
# aren't notices, so they aren't here; lesson_cancelled_account_off, never pushed, is.
class NoticeList
  PER_PAGE = 30
  SHOWN_FOR = 90.days

  # A notice whose words are gone (what it was about was deleted since, or its words fail on it) keeps
  # its row, with these words, and opens Home on its side: leaving it out would make the bell's
  # number count a row nobody can see.
  GONE_TITLE = "This has changed".freeze
  GONE_BODY = "What this notification said is no longer up to date.".freeze
  HOMES = { "coach" => "/home", "student" => "/my/home" }.freeze

  def self.recent(user, now: Time.current)
    Notification.where(user_id: user.id).where(created_at: (now - SHOWN_FOR)..)
  end

  def self.unread(user, now: Time.current) = recent(user, now: now).where(read_at: nil).count

  # Marks one of the login's recent notices read; nil when it isn't one. Sent twice, it stays read
  # from the first time.
  def self.read(user, id, now: Time.current)
    notification = recent(user, now: now).find_by(id: id) or return
    Notification.where(id: notification.id, read_at: nil).update_all(read_at: now, updated_at: now)
    notification
  end

  def initialize(user, page: 1, now: Time.current)
    @user = user
    @page = [ page.to_i, 1 ].max
    @now = now
  end

  def call
    # One more than a page, to know whether there is a next page.
    found = self.class.recent(@user, now: @now).includes(:user, :lesson, :recurring_series, :coach_holiday)
                .order(created_at: :desc, id: :desc).offset((@page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
    { notifications: found.first(PER_PAGE).map { item(_1) }, next_page: (@page + 1 if found.size > PER_PAGE),
      unread: self.class.unread(@user, now: @now) }
  end

  private

  def item(notification)
    side, message = worded(notification)
    title, body, address = message ? [ message.title, message.body, message.address ] : [ GONE_TITLE, GONE_BODY, HOMES.fetch(side) ]
    { id: notification.id, recorded_at: notification.created_at.in_time_zone.iso8601, when: Chat::Labels.short(notification.created_at, @now),
      title: title, body: body, address: address, side: side, read: notification.read_at.present? }
  end

  # [side, message]; the message is nil when the words are gone.
  def worded(notification)
    words = Push::Words.new(notification)
    side = words.side
    [ side, words.message ]
  rescue StandardError => e
    # One notice whose words fail must not take the whole list down.
    Rails.logger.error("Notice #{notification.id} not worded for the list: #{e.class}: #{e.message}")
    [ side || "student", nil ]
  end
end
