require "test_helper"

# Firebase, Amazon or Google Calendar slow or out of reach: nobody waits who doesn't need them.
class SlowHelpersTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "what waits for them goes after the other jobs" do
    waiting = [ PushJob, ChatPushJob, ReminderPushJob, ScheduledPushJob, SendEmailJob, CalendarEventsJob, CalendarBusyJob ]
    others = [ CardChargesJob, CardHoldsJob, ClassPaymentsJob, LapseRequestsJob, PayoutsJob, PasswordResetCodeJob, SignInCodeJob ]
    assert_operator waiting.map { _1.new.priority }.min, :>, others.map { _1.new.priority.to_i }.max
  end

  # The jobs with no limit of their own. Each moves money or gives up places in time, or is quick, or
  # runs once a night (the ones that ask Google Maps or delete photos, minutes apart between 3 and 4 am).
  NO_LIMIT = %w[BooksJob CancelSmallClassesJob CardRefundsJob ClearDisagreementFilesJob ClearIdPicturesJob
                ClearInvitedStudentsJob ClearOldRecordsJob ClearPlacePositionsJob ClosedSignInJob DayHoursJob DisputesJob ExtendSeriesJob ExtendWeeklyClassesJob
                FeeNoticeJob GiveClassPlacesJob LapseRequestsJob LostJobsJob MoneyWatchJob PackageCreditsJob RenewPackageJob
                ReportAlertJob SendPayoutJob StaffWorkJob StuckMoneyJob TopUpCreditJob TripStartPositionsJob UrgentEmailJob
                WeatherCreditJob].freeze

  # Move money themselves: their limit only keeps two of their own runs apart, so they take the places kept free for money.
  MONEY = [ CardChargesJob, CardHoldsJob, ClassPaymentsJob, PayoutsJob ].freeze

  test "whatever helper is silent, two job places stay free for charges, holds and payouts" do
    jobs = Rails.root.glob("app/jobs/*_job.rb").map { _1.basename(".rb").to_s.camelize.constantize } - [ ApplicationJob ]
    limited, free = (jobs - MONEY).partition(&:concurrency_limit)
    assert_equal NO_LIMIT, free.map(&:name).sort,
                 "A job that waits for an outside service needs one of ApplicationJob's limits. Any other goes in NO_LIMIT."

    taken = limited.uniq { [ _1.concurrency_group, _1.concurrency_key ] }.sum(&:concurrency_limit)
    threads = ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/queue.yml"))["production"]["workers"].sum { _1["threads"] }
    assert_operator threads - taken, :>=, 2
  end

  test "all emails share one limit, whoever they are to, and so do all pushes" do
    emails = [ CodeMailer.password_changed(users(:marcus)), CodeMailer.password_changed(users(:lisa)) ].map(&:deliver_later)
    assert_equal 1, [ *emails, PasswordResetCodeJob.new("a@example.sg"), SignInCodeJob.new("u", "google") ].map(&:concurrency_key).uniq.size
    assert_equal 1, [ PushJob.new("n1", "p1"), PushJob.new("n2", "p2"), ChatPushJob.new("m", "r", "p") ].map(&:concurrency_key).uniq.size
  end

  test "calendars are read by one run at a time, and one person's own reading isn't held up by it" do
    all, one = CalendarBusyJob.new, CalendarBusyJob.new(user_id: "u1")
    assert_equal [ 1, :discard ], [ CalendarBusyJob.concurrency_limit, CalendarBusyJob.concurrency_on_conflict ]
    assert_equal all.concurrency_key, CalendarBusyJob.new.concurrency_key
    assert_not_equal all.concurrency_key, one.concurrency_key
  end

  # Sends an email and a code at 7 am, while every try to send meets error, until 1 pm. Returns when staff were told.
  def morning_with(error)
    travel_to t("2026-12-14 07:00")
    down = true
    CodeMailer.password_changed(users(:marcus)).deliver_later
    PasswordResetCodeJob.perform_later(users(:lisa).email)
    told = []
    Mail::TestMailer.class_eval { alias_method :really_deliver!, :deliver! }
    Mail::TestMailer.define_method(:deliver!) { |mail| down ? raise(error) : really_deliver!(mail) }
    until Time.current >= t("2026-12-14 14:15")
      down = Time.current < t("2026-12-14 13:00")
      told.concat(capture_error_reports(error.class) { perform_enqueued_jobs(at: Time.current) }.map { Time.current })
      yield if block_given?
      travel 1.minute
    end
    told
  ensure
    Mail::TestMailer.class_eval { alias_method :deliver!, :really_deliver!; remove_method :really_deliver! }
  end

  test "a morning without the mail server: the email goes out once, within about an hour, and staff are told once" do
    assert_equal 1, morning_with(Errno::ECONNREFUSED.new).size
    assert_equal [ [ users(:marcus).email ] ], ActionMailer::Base.deliveries.map(&:to)
    assert_no_enqueued_jobs only: [ SendEmailJob, PasswordResetCodeJob ]
  end

  # The night trial of 24 Dec 2026: an approved lesson's reminder was left out while the server was silent, and that counted as its answer.
  test "an email that is left out while the mail server is down doesn't say that it is back: staff are told once" do
    done = Notification.create!(user: users(:lisa), kind: "lesson_needs_approval", lesson: lessons(:chloe_dec_19), data: { amount_cents: 8000 })
    lessons(:chloe_dec_19).update!(status: "cancelled")
    assert_equal 1, (morning_with(Errno::ECONNREFUSED.new) { ReminderMailer.urgent(done).deliver_later if Time.current.min % 10 == 5 }).size
    assert_equal [ [ users(:marcus).email ] ], ActionMailer::Base.deliveries.map(&:to)
    assert_nil JobRun.finished_at("told_down_email")
  end

  test "a wrong mail password: staff are told at the first refusal, once, and the email goes when it is put right" do
    assert_equal [ t("2026-12-14 07:00") ], morning_with(Net::SMTPAuthenticationError.new("535 Authentication Credentials Invalid"))
    assert_equal [ [ users(:marcus).email ] ], ActionMailer::Base.deliveries.map(&:to)
    assert_no_enqueued_jobs only: [ SendEmailJob, PasswordResetCodeJob ]
    assert_nil JobRun.finished_at("told_down_email_login")
  end

  test "with the storage down a page of photos waits for it once, and asks again a minute later" do
    asked = 0
    store = Object.new
    store.define_singleton_method(:read_url) { |*, **| (asked += 1) && raise(MediaStore::Unavailable, "down") }
    cache, Rails.cache = Rails.cache, ActiveSupport::Cache::MemoryStore.new
    travel_to t("2026-12-14 07:00")
    MediaStore.stub(:current, store) do
      reports = capture_error_reports(MediaStore::Unavailable) do
        assert_equal [ nil ] * 20, 20.times.map { Coach::Media.link("coaches/#{_1}/photo/a.jpg") }
        assert_equal 1, asked
        travel 61.seconds
        Coach::Media.link("coaches/1/photo/a.jpg")
        assert_equal 2, asked
        travel 10.minutes
        2.times { Coach::Media.link("coaches/1/photo/a.jpg"); travel 61.seconds }
      end
      assert_equal 1, reports.size

      store.define_singleton_method(:read_url) { |key, **| "https://photos.example/#{key}" }
      assert_equal "https://photos.example/coaches/1/photo/a.jpg", Coach::Media.link("coaches/1/photo/a.jpg")
      assert_nil JobRun.finished_at("told_down_pictures")
    end
  ensure
    Rails.cache = cache
  end
end
