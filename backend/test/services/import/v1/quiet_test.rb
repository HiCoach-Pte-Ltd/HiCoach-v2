require "test_helper"

# What the import must never do, tried one by one with Quiet on: each is stopped before it happens.
class Import::V1::QuietTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  Reached = Import::V1::Quiet::Reached

  def quietly(&) = Import::V1::Quiet.during(&)

  def email
    ActionMailer::Base.mail(from: "no-reply@hicoach.app", to: users(:lisa).email, subject: "Your lesson", body: "Hello")
  end

  test "queueing a job is stopped" do
    assert_raises(Reached) { quietly { ExtendSeriesJob.perform_later } }
    assert_raises(Reached) { quietly { ActiveJob.perform_all_later(ExtendSeriesJob.new, ExtendSeriesJob.new) } }
    assert_no_enqueued_jobs
  end

  class AfterCommitJob < ApplicationJob
    self.enqueue_after_transaction_commit = true
    def perform = nil
  end

  test "a job that waits for the commit is stopped when it is handed over, not after the commit" do
    ApplicationRecord.transaction(requires_new: true) do
      quietly do
        assert_raises(Reached) { AfterCommitJob.perform_later }
        assert_raises(Reached) { ActiveJob.perform_all_later(AfterCommitJob.new, AfterCommitJob.new) }
      end
    end

    assert_no_enqueued_jobs
  end

  test "sending an email is stopped, now or later" do
    assert_raises(Reached) { quietly { email.deliver_now } }
    assert_raises(Reached) { quietly { email.deliver_later } }
    assert_empty ActionMailer::Base.deliveries
    assert_no_enqueued_jobs
  end

  test "a call to the payment company is stopped before a connection is opened" do
    airwallex = Payments::Airwallex.new(client_id: "made-up", api_key: "made-up")

    assert_raises(Reached) { quietly { airwallex.create_customer(users(:lisa)) } }
  end

  test "a push to a phone is stopped, queued or sent" do
    phone = give_phone(users(:daniel))
    notification = Notification.create!(user: users(:daniel), kind: "booking_requested", lesson: lessons(:priya_request))
    signed = Struct.new(:token) { def apply(headers) = headers.merge(authorization: "Bearer made-up") }.new
    fcm = Push::Fcm.new(project: "hicoach-test", credentials: signed)
    message = Push::Words.for(notification)

    assert_raises(Reached) { quietly { Push.send_for(notification) } }
    assert_raises(Reached) { quietly { fcm.deliver(phone, message) } }
    assert_no_enqueued_jobs
  end

  test "any other web request is stopped" do
    assert_raises(Reached) { quietly { Net::HTTP.get(URI("https://hicoach.app/")) } }
  end

  test "a live message to an open app is stopped" do
    assert_raises(Reached) { quietly { ActionCable.server.broadcast("chat", { event: "message" }) } }
  end

  test "saving, touching or destroying a record with its callbacks is stopped" do
    assert_raises(Reached) { quietly { users(:lisa).update!(name: "Changed") } }
    assert_raises(Reached) { quietly { users(:lisa).touch } }
    assert_raises(Reached) { quietly { Notification.create!(user: users(:lisa), kind: "lesson_cancelled_by_coach") } }
    assert_raises(Reached) { quietly { users(:sarah_chen).destroy } }
    assert_equal "Lisa Moh", users(:lisa).reload.name
    assert User.exists?(users(:sarah_chen).id)
  end

  test "rows written without callbacks go in" do
    quietly { User.insert_all!([ { email: "new@example.sg", name: "New" } ]) }

    assert User.exists?(email: "new@example.sg")
  end

  test "it is off again afterwards, also when the work inside failed" do
    assert_raises(Reached) { quietly { ExtendSeriesJob.perform_later } }

    assert_not Import::V1::Quiet.on?
    assert_enqueued_jobs(1) { ExtendSeriesJob.perform_later }
    assert users(:lisa).update(name: "Lisa M")
  end
end
