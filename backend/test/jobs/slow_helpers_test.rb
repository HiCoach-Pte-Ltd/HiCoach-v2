require "test_helper"

# Firebase, Amazon or Google Calendar slow or out of reach: nobody waits who doesn't need them.
class SlowHelpersTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "what waits for them goes after the other jobs" do
    waiting = [ PushJob, ChatPushJob, ReminderPushJob, ScheduledPushJob, SendEmailJob, CalendarEventsJob, CalendarBusyJob ]
    others = [ CardChargesJob, CardHoldsJob, ClassPaymentsJob, LapseRequestsJob, PayoutsJob, PasswordResetCodeJob, SignInCodeJob ]
    assert_operator waiting.map { _1.new.priority }.min, :>, others.map { _1.new.priority.to_i }.max
  end

  test "pushes, emails and codes together leave job places free, whatever they wait for" do
    threads = ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/queue.yml"))["production"]["workers"].sum { _1["threads"] }
    pushes = [ PushJob.new("n1", "p1"), PushJob.new("n2", "p2"), ChatPushJob.new("m", "r", "p"), ReminderPushJob.new("u", "p", []), ScheduledPushJob.new("u", "p", "k", "r") ]
    emails = [ CodeMailer.password_changed(users(:marcus)), CodeMailer.password_changed(users(:lisa)) ].map(&:deliver_later)
    codes = [ PasswordResetCodeJob.new("a@example.sg"), PasswordResetCodeJob.new("b@example.sg"), SignInCodeJob.new("u", "google") ]
    kinds = [ pushes, emails, codes ]
    assert_equal [ 1, 1, 1 ], kinds.map { |jobs| jobs.map(&:concurrency_key).uniq.size }, "one limit for each kind"
    assert_equal 3, kinds.map { _1.first.concurrency_key }.uniq.size
    assert_operator threads - kinds.sum { _1.first.class.concurrency_limit }, :>=, 2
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
