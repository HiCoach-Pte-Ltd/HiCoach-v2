class CoachProfile < ApplicationRecord
  SLUG_FORMAT = /\A[a-z0-9]+(-[a-z0-9]+)*\z/

  # The choices in the coach's settings (spec, "Coach set-up, 7 Dec 2026").
  CANCELLATION_HOURS = [ 2, 4, 6, 12, 24, 48, 72 ].freeze
  # The night-before window: on the hour from 6 pm to 10 pm (minutes after midnight).
  NIGHT_BEFORE_MINUTES = (18..22).map { _1 * 60 }.freeze
  MINIMUM_NOTICE_HOURS = [ 0, 1, 2, 3, 6, 12, 24 ].freeze
  # spec, "Smart scheduling with travel time": none by default, or 5 to 30 minutes.
  TRAVEL_MINUTES = [ 0, 5, 10, 15, 20, 25, 30 ].freeze
  # How many times one reschedule request can offer; nil (not in the list) is no limit, 0 is no
  # reschedule requests.
  RESCHEDULE_TIMES_LIMITS = [ 0, 1, 2, 3, 5 ].freeze
  # v1's coach tags (spec, "Student web app") without "Trial Class", which a promo code for new students
  # replaces (Joshua, 21 Dec 2026), in the order students see them.
  TAGS = {
    "balls_provided" => "Balls provided", "kid_friendly" => "Kid-friendly", "group_lessons" => "Group lessons",
    "court_provided" => "Court provided", "court_booking_required" => "Court booking required"
  }.freeze
  MAX_SURCHARGE_TIERS = 5
  # Whole km and whole dollars (spec, 7 Dec 2026); the most of each guards against a typing slip.
  SURCHARGE_KM = (1..100)
  SURCHARGE_CENTS = (100..50_000)
  TRIPS_START_FROM_LENGTH = 120
  # "About you", the bio (spec, "About the coach, 23 Dec 2026"). One moved from the old app may be longer: it stays
  # whole until the coach changes it, and never stops another setting from being saved.
  BIO_LENGTH = 2_000

  belongs_to :user
  # Where the coach's trips start, picked from Google's suggestions; nil for a start that was only typed.
  belongs_to :trips_start_place, class_name: "Place", optional: true
  has_many :coach_sports, dependent: :destroy
  has_many :package_purchases, dependent: :destroy
  has_many :package_links, dependent: :destroy
  has_many :packages, dependent: :destroy
  has_many :sports, through: :coach_sports
  has_many :coach_students, dependent: :destroy
  has_many :student_notes, dependent: :destroy
  has_many :weekly_availabilities, dependent: :destroy
  has_many :single_date_hours, class_name: "SingleDateHours", dependent: :delete_all
  has_many :coach_holidays, dependent: :destroy
  has_many :day_hours, class_name: "CoachDayHours", dependent: :delete_all
  has_many :coach_earnings, dependent: :destroy
  has_many :booking_page_views, dependent: :delete_all
  has_many :trip_starts, dependent: :delete_all
  has_many :travel_looks, dependent: :delete_all
  has_many :withdrawals, dependent: :destroy
  has_many :bank_accounts, class_name: "CoachBankAccount", dependent: :destroy
  has_many :penalty_points, dependent: :destroy
  has_many :verifications, class_name: "CoachVerification", dependent: :destroy
  has_many :id_pictures, dependent: :destroy
  has_many :old_slugs, class_name: "CoachProfileOldSlug", dependent: :destroy
  has_many :lesson_links, dependent: :destroy
  has_many :group_classes, dependent: :destroy
  has_many :group_class_series, dependent: :destroy
  has_many :invited_students, dependent: :destroy
  has_many :conversations, dependent: :destroy
  has_many :reviews, dependent: :delete_all
  has_many :favourites, dependent: :delete_all
  has_many :profile_reports, dependent: :delete_all
  # The coach's own promo codes (PromoCodes); a code that was used can't go.
  has_many :promo_codes, dependent: :destroy

  before_validation :generate_slug, on: :create, if: -> { slug.blank? }
  after_save :keep_trips_start, if: :saved_change_to_trips_start_place_id?

  validates :slug, presence: true, uniqueness: true, format: { with: SLUG_FORMAT }
  validate :slug_not_kept_by_another_coach
  validates :cancellation_window_hours, inclusion: { in: CANCELLATION_HOURS }
  validates :cancellation_night_before_minute, inclusion: { in: NIGHT_BEFORE_MINUTES }, allow_nil: true
  validates :minimum_notice_hours, inclusion: { in: MINIMUM_NOTICE_HOURS }
  validates :travel_minutes, inclusion: { in: TRAVEL_MINUTES }
  validates :weather_step_minutes, inclusion: { in: WeatherReport::STEPS }
  validates :reschedule_times_limit, inclusion: { in: RESCHEDULE_TIMES_LIMITS }, allow_nil: true
  validates :trips_start_from, length: { maximum: TRIPS_START_FROM_LENGTH }
  validates :bio, length: { maximum: BIO_LENGTH }, if: :bio_changed?
  validate :tags_are_known
  validate :surcharge_tiers_in_order

  # The coach's hours on that Singapore date, as [start_minute, end_minute] pairs, earliest first: the date's own
  # (SingleDateHours) when it has any, else the usual ones of its weekday. Holidays are not looked at.
  def hours_on(date)
    own = single_date_hours.select { _1.on == date }
    (own.presence || weekly_availabilities.select { _1.weekday == date.cwday }).map { [ _1.start_minute, _1.end_minute ] }.sort
  end

  # What a lesson or series takes from the coach's settings when it is booked and then keeps (rule 11
  # of the plan review): the cancellation window and the weather step.
  def booked_settings
    { cancellation_window_hours: cancellation_window_hours, cancellation_night_before_minute: cancellation_night_before_minute,
      weather_step_minutes: weather_step_minutes,
      # The distance charges as they are now: a lesson keeps the ones it was booked with (Surcharges).
      surcharge_tiers: surcharge_tiers, surcharge_when_no_trip: surcharge_when_no_trip }
  end

  # The most times one reschedule request can offer (nil: no limit). The coach proposing a new time
  # can always offer one, even when students can't ask to reschedule (spec, 7 Dec 2026).
  def reschedule_times_for_coach
    reschedule_times_limit && [ reschedule_times_limit, 1 ].max
  end

  # The sport a form is for, from the sport_id it sent: a coach with one sport needn't say which.
  # nil when it isn't one of the coach's sports.
  def sport_for(sport_id)
    list = sports.to_a
    list.one? && sport_id.blank? ? list.first : list.find { _1.id == sport_id.to_s }
  end

  # What a notice to the coach calls a student or a parent, as others can read it on a locked phone: "Priya". The whole
  # name when another student, parent or person asking for a lesson has the same first name (Family.first_name is a family's).
  def short_name(name)
    first = Copy.first_name(name)
    (people_names - [ name ]).any? { Copy.first_name(_1) == first } ? name : first
  end

  # What HiCoach staff have checked (Admin::Verification): the ID and a coaching certificate, or the ID.
  # Coach::Badge says it to students.
  def verified? = verified_at.present?
  def id_checked? = id_checked_at.present?

  # Whether both were checked. Not for a coach with the old app's mark whose ID alone was ticked since (Payouts::IdFirst).
  def both_checked?
    verified? && id_checked? && verifications.reject { _1.action == "id_refused" }.max_by(&:created_at)&.action != "id_checked"
  end

  # The penalty points that count now (PenaltyPoint.count_now).
  def penalty_points_now(now = Time.current) = PenaltyPoint.count_now(penalty_points.to_a, now)

  # The day the import moved the coach from the old app, in Singapore; nil for one who joined in v2. v2 has the
  # lessons they gave there and not what those paid.
  def moved_on = V1Import.where(v2_table: "coach_profiles", v2_id: id).minimum(:created_at)&.in_time_zone&.to_date

  # Hidden from search while the coach has 5 or more points (Decided 9 Dec 2026). Existing students can
  # still book them.
  def hidden_from_search?(now = Time.current) = penalty_points_now(now) >= PenaltyPoint::HIDDEN_AT

  # The booking page's address, e.g. "https://hicoach.app/daniel-reyes" (WebAddress).
  def booking_page_url = WebAddress.url(slug)

  # The photo to show: an uploaded one through a signed link (Coach::Media), else photo_url (a photo
  # from elsewhere, such as the v1 import), else nil. Nil for a coach who closed their account: the
  # file is deleted then, and nobody is shown it while the bucket hasn't done so yet
  # (Coach::CloseAccount#delete_outside).
  def photo_link
    return if Identity::Access.closed?(user)

    photo_key ? Coach::Media.link(photo_key) : photo_url.presence
  end

  # The showcase video's signed link, or nil; nil for a coach who closed their account, as the photo.
  def video_link = (Coach::Media.link(video_key) if video_key && !Identity::Access.closed?(user))

  private

  # Read once for each coach loaded, as a page of notices asks for many.
  def people_names
    @people_names ||= [ CoachStudent, Lesson.waiting_for_coach, RecurringSeries.where(status: "waiting_for_coach") ].flat_map do |people|
      people.where(coach_profile: self).joins(:learner, :payer).pluck("learners.name", "users.name")
    end.flatten.uniq
  end

  def keep_trips_start = trip_starts.create!(place: trips_start_place, started_at: Time.current)

  def tags_are_known
    unknown = Array(tags) - TAGS.keys
    errors.add(:tags, "contains unknown tags: #{unknown.join(', ')}") if unknown.any?
    errors.add(:tags, "has a tag twice") if Array(tags).uniq.size != Array(tags).size
  end

  # Up to 5 tiers, each {"km", "cents"} in whole km and whole dollars, nearest first, no two at the same
  # distance (spec, "Distance surcharges").
  def surcharge_tiers_in_order
    tiers = surcharge_tiers
    return errors.add(:surcharge_tiers, "must be a list") unless tiers.is_a?(Array)
    return errors.add(:surcharge_tiers, "has more than #{MAX_SURCHARGE_TIERS} tiers") if tiers.size > MAX_SURCHARGE_TIERS

    good = tiers.all? do |tier|
      tier.is_a?(Hash) && tier.keys.sort == %w[cents km] && SURCHARGE_KM.cover?(tier["km"]) && tier["km"].is_a?(Integer) &&
        tier["cents"].is_a?(Integer) && SURCHARGE_CENTS.cover?(tier["cents"]) && (tier["cents"] % 100).zero?
    end
    return errors.add(:surcharge_tiers, "has a tier that isn't whole km and whole dollars") unless good

    kms = tiers.map { _1["km"] }
    errors.add(:surcharge_tiers, "must go from nearest to farthest") unless kms.each_cons(2).all? { |a, b| a < b }
  end

  # An old address is never given to another coach (spec, 7 Dec 2026).
  def slug_not_kept_by_another_coach
    errors.add(:slug, :taken) if CoachProfileOldSlug.where(slug: slug).where.not(coach_profile_id: id).exists?
  end

  # "Daniel Reyes" -> daniel-reyes, then daniel-reyes-2, -3 ... until it is free and one the coach could
  # have picked (Coach::BookingPage.usable?: 3 to 30 characters, not a word of the site's own). A name
  # with no Latin letters starts from "coach" (itself a site word, so "coach-2"). An underscore, which
  # parameterize keeps and an address can't have, is a space, so "Jo_Tan" is jo-tan and the loop ends.
  def generate_slug
    self.slug = self.class.free_slug(user&.name)
  end

  # taken: addresses given out in this same go and not saved yet (the v1 import writes many at once).
  def self.free_slug(name, taken: Set.new)
    base = name.to_s.tr("_", " ").parameterize.first(Coach::BookingPage::LENGTH.max).chomp("-").presence || "coach"
    candidate = base
    n = 2
    until Coach::BookingPage.usable?(candidate) && !taken.include?(candidate) &&
          !CoachProfile.exists?(slug: candidate) && !CoachProfileOldSlug.exists?(slug: candidate)
      suffix = "-#{n}"
      candidate = base.first(Coach::BookingPage::LENGTH.max - suffix.length).chomp("-") + suffix
      n += 1
    end
    candidate
  end
end
