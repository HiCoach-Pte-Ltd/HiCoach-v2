require "test_helper"
require "support/own_connections"
require_relative "admin_test_helper"

# A form of the admin panel sent twice at the same moment (a double press, or a connection that dropped and was
# tried again) adds one thing, and both presses say it worked. Each request has its own database connection, as
# for real, so this test runs outside a transaction and clears up after itself.
class AdminDoublePressTest < ActionDispatch::IntegrationTest
  include AdminTestHelper
  include OwnConnections

  self.use_transactional_tests = false

  PNG = "\x89PNG\r\n\x1A\n#{'x' * 100}".b

  setup do
    @before = User.ids
    @store = MediaStore.current = MediaStore::Fake.new
    @tabs = Array.new(2) { open_session.tap { |tab| tab.extend(AdminTestHelper).sign_in_staff } }
    @sam = User.find_by!(email: "sam@hicoach.app")
  end

  teardown do
    finish_threads
    MediaStore.current = MediaStore::Fake.new
    Banner.where(created_by: @sam).delete_all
    PenaltyPoint.where(added_by: @sam).delete_all
    if @chat
      ChatOpening.where(conversation: @chat).delete_all
      Message.where(conversation: @chat).delete_all
      @chat.delete
    end
    people = User.where(id: User.ids - @before)
    StaffMember.where(email: "sam@hicoach.app").delete_all
    SecurityEvent.where(user_id: people.ids).delete_all
    people.delete_all
  end

  def coach = coach_profiles(:daniel)

  # What the page's own form sends with it, whatever is typed.
  def press_on(page, form)
    @tabs.first.get page
    @tabs.first.css_select("form[action='#{form}'] input[name=press]").sole["value"]
  end

  # Both presses are on their way before either is answered. What each answered: where it leads and what it says.
  def press_twice(path, params, waiting:)
    presses = @tabs.map { |tab| on_its_own_connection { tab.post path, params: params.call } }
    wait_until("both presses wait") { waiting.call == 2 }
    yield
    assert_equal %i[done done], presses.map(&:value)
    @tabs.map { [ _1.response.status, _1.flash[:notice], _1.flash[:alert] ] }
  end

  def waiting_for_a_row
    ActiveRecord::Base.connection.select_value(
      "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'"
    )
  end

  test "Add a point pressed twice gives the coach one point, and the form opened again gives another" do
    page, form = "/admin/coaches/#{coach.id}", "/admin/coaches/#{coach.id}/penalty_points"
    note = "Late cancellations reported by students"
    press = press_on(page, form)
    go = gate
    hold_lock_of(coach, go)
    answers = press_twice(form, -> { { note: note, press: press } }, waiting: -> { waiting_for_a_coach }) { go << true }
    assert_equal [ [ 302, "Point added. Daniel Reyes has 1 point now.", nil ] ] * 2, answers
    assert_equal [ note ], PenaltyPoint.where(coach_profile: coach, added_by: @sam).pluck(:note)

    @tabs.first.post form, params: { note: note, press: press_on(page, form) }
    assert_equal "Point added. Daniel Reyes has 2 points now.", @tabs.first.flash[:notice]
  end

  test "a message from HiCoach sent twice is in the chat once, and is pushed once" do
    @chat = Conversation.create!(coach_profile: coach, person: users(:lisa))
    page, form = "/admin/chats/#{@chat.id}", "/admin/chats/#{@chat.id}/messages"
    press = press_on(page, form)
    go, held, pushed = gate, Queue.new, Queue.new
    on_its_own_connection { @chat.with_lock { (held << true) && go.pop } }
    assert held.pop(timeout: 5)
    answers = Push.stub(:send_for_chat, ->(message) { pushed << message.body }) do
      press_twice(form, -> { { text: "We've asked Daniel to reply.", press: press } }, waiting: -> { waiting_for_a_row }) { go << true }
    end
    assert_equal [ [ 302, "Sent as HiCoach.", nil ] ] * 2, answers
    assert_equal [ [ "We've asked Daniel to reply." ], 1 ], [ @chat.messages.pluck(:body), pushed.size ]

    @tabs.first.post form, params: { text: "We've asked Daniel to reply.", press: press_on(page, form) }
    assert_equal 2, @chat.messages.count, "the same words can be sent again on purpose"
  end

  test "Put up pressed twice puts up one banner and keeps one image" do
    press = press_on("/admin/banners", "/admin/banners")
    go, saving, keys = gate, Queue.new, Queue.new
    write = @store.method(:write)
    @store.define_singleton_method(:write) do |key, *rest, **more|
      write.call(key, *rest, **more)
      keys << key
      saving << true
      go.pop
    end
    params = lambda do
      { image: Rack::Test::UploadedFile.new(StringIO.new(PNG), "image/png", original_filename: "banner.png"), alt_text: "20% off",
        starts_on: "2026-12-20", ends_on: "2026-12-31", press: press }
    end
    answers = press_twice("/admin/banners", params, waiting: -> { saving.size }) { 2.times { go << true } }
    assert_equal [ [ 302, "The banner is saved.", nil ] ] * 2, answers
    banner = Banner.where(created_by: @sam).sole
    keys = Array.new(2) { keys.pop }
    assert_equal [ [ banner.image_key ], keys - [ banner.image_key ] ], [ keys.select { @store.info(_1) }, @store.deleted ]
  end
end
