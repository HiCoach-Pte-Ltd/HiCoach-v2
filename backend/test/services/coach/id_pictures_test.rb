require "test_helper"

# A coach sends pictures of their ID, staff press one of two buttons, and the pictures are deleted (Coach::IdPictures,
# Admin::IdCheck; D132, Joshua, 26 Dec 2026). The files are made up.
class Coach::IdPicturesTest < ActiveSupport::TestCase
  NOW = "2026-12-12 09:00".freeze

  def mei = coach_profiles(:mei)
  def nina = users(:nina)
  def pictures(now = Time.current) = Coach::IdPictures.new(CoachProfile.find(mei.id), now: now)
  def check = Admin::IdCheck.new(CoachProfile.find(mei.id), by: nina)
  def waiting = IdPicture.waiting.where(coach_profile: mei).ids

  setup do
    travel_to t(NOW)
    @store = MediaStore.current = MediaStore::Fake.new
    StaffMember.create!(email: "nina@hicoach.app", user: nina, approves_payouts: true)
  end
  teardown do
    MediaStore.current = MediaStore::Fake.new
    Payments.gateway = nil
  end

  # What the app does for one side: asks for the link and sends the file there.
  def upload(side, type: "image/jpeg", start: nil)
    id = pictures.start!(side: side, content_type: type, byte_size: 5000)[:id]
    @store.put(IdPicture.find(id).key, byte_size: 5000, content_type: type, start: start)
    id
  end

  def send_both = pictures.send!([ upload("front"), upload("back") ])
  def close
    # Nothing may be outstanding.
    Lesson.where(coach_profile: mei).update_all(status: "cancelled")
    Identity::CloseAccount.new(mei.user, now: Time.current).close!("CLOSE")
  end
  def told = Notification.where(user: mei.user, kind: "id_picture_needed").map { [ _1.title, _1.body ] }
  def refused(&) = assert_raises(Requests::Refused, &).code
  def keys = IdPicture.where(coach_profile: mei).pluck(:key)

  # S$50 to be paid to Mei, for whom nobody has checked an ID.
  def owed
    Payments.gateway = Payments::Fake.new
    mei.bank_accounts.create!(recipient_id: "ben_mei", bank: "ocbc", last4: "5678", created_at: t("2026-11-01 09:00"))
    CoachEarning.create!(coach_profile: mei, amount_cents: 5000, source: "package_upfront", earned_at: t("2026-12-10 09:00"))
  end

  test "both sides are sent, wait for staff, and are deleted once the ID is fine" do
    assert_equal [ "send", %w[front back] ], [ pictures.call[:state], pictures.call[:sides].pluck(:side) ]
    answer = send_both
    assert_equal [ "waiting", [], nil ], answer.values_at(:state, :sides, :button)
    assert_equal "Your ID is being checked", pictures.row[:title]
    assert_equal [ 1, [ mei.id ] ], [ Coach::IdPictures.waiting_count, Coach::IdPictures.waiting.keys ]

    sent = keys
    assert_equal "Mei Tan's ID is checked.", check.fine!(card: "nric", seen: waiting)
    assert_equal sent.sort, @store.deleted.sort
    assert_equal [ t(NOW), nil ], mei.reload.values_at(:id_checked_at, :verified_at)
    assert_equal [ "id_checked", nina.id ], mei.verifications.sole.values_at(:action, :staff_id)
    assert_equal [ "checked", nil, 0 ], [ pictures.state, pictures.row, Coach::IdPictures.waiting_count ]
    assert_equal "id_checked", refused { upload("front") }
  end

  test "asked again: the pictures go, the coach reads why, and sends new ones" do
    send_both
    check.ask_again!("The date of issue is blurred.", seen: waiting)
    assert_equal 2, @store.deleted.size
    assert_equal "HiCoach needs new pictures: The date of issue is blurred.", pictures.call[:asked_again_line]
    assert_equal "HiCoach needs new pictures.", pictures.row[:line]
    assert_nil mei.reload.id_checked_at
    assert_equal [ "New picture needed", "Please send a new picture of your ID." ], told.sole
    message = Push::Words.for(Notification.find_by!(kind: "id_picture_needed"))
    assert_equal [ "/settings/id-check", false, "other" ], [ message.address, message.alarm, message.channel ]
    send_both
    assert_equal [ "waiting", nil ], pictures.call.values_at(:state, :asked_again_line)
  end

  test "asked again while a withdrawal waits: the notice says so, and nobody who can't sign in gets one" do
    owed
    Coach::Withdraw.new(mei, now: Time.current).call
    send_both
    check.ask_again!("Blurred", seen: waiting)
    assert_equal "Please send a new picture of your ID. Your first payout waits for it.", told.sole.last
    send_both
    close
    check.ask_again!("Blurred", seen: waiting)
    assert_equal 1, told.size
  end

  test "the reason is said where the pictures are sent, and never that a law asks for it" do
    owed
    assert_equal "We check who you are before your first payout. This helps prevent fraud and money laundering.", pictures.call[:lines].first
    assert_no_match(/\blaws?\b|required/, pictures.call.to_json)
  end

  test "on the test site it says not to send a real ID" do
    before = ENV["HICOACH_STAGING"]
    assert_not_includes pictures.call[:lines], Coach::IdPictures::TEST_SITE
    ENV["HICOACH_STAGING"] = "1"
    assert_equal "This is the test site. Don't send your real ID: any picture will do.", pictures.call[:lines].last
  ensure
    ENV["HICOACH_STAGING"] = before
  end

  test "neither button does anything when no picture waits" do
    [ -> { check.fine!(card: "nric", seen: nil) }, -> { check.ask_again!("Blurred", seen: []) } ].each do |press|
      assert_match "These pictures are gone", assert_raises(Admin::Refused, &press).message
    end
    assert_equal [ nil, 0 ], [ mei.reload.id_checked_at, mei.verifications.count ]
  end

  test "asked again never makes an ID alone read as an ID and a certificate" do
    mei.update!(verified_at: 1.month.ago, id_checked_at: 1.day.ago)
    mei.verifications.create!(staff: nina, action: "id_checked", note: "NRIC", created_at: 1.day.ago)
    mei.verifications.create!(staff: nina, action: "id_refused", note: "Blurred", created_at: 1.hour.ago)
    assert_not mei.reload.both_checked?
  end

  test "Home says what the payout waits for: a picture, the check, or a new picture" do
    owed
    home = -> { Coach::Wallet.new(CoachProfile.find(mei.id), now: Time.current).id_line }
    assert_equal "Send a picture of your ID. Your first payout waits until HiCoach has checked it.", home.call
    send_both
    assert_equal "Your first payout waits until HiCoach has checked your ID.", home.call
    check.ask_again!("Blurred", seen: waiting)
    assert_equal "HiCoach needs new pictures of your ID. Your first payout waits until it has checked them.", home.call
  end

  test "a button on a page that showed other pictures does nothing" do
    send_both
    old = waiting
    check.ask_again!("Blurred", seen: old)
    send_both
    [ -> { check.fine!(card: "nric", seen: old) }, -> { check.fine!(card: "nric", seen: nil) }, -> { check.ask_again!("Blurred", seen: old) } ].each do |press|
      assert_match "These pictures are gone", assert_raises(Admin::Refused, &press).message
    end
    assert_equal [ nil, 2 ], [ mei.reload.id_checked_at, waiting.size ]
  end

  test "a reason with an NRIC number in it is refused and kept nowhere" do
    send_both
    [ "S1234567D is blurred", "g1234567x", "Read S 1234 567 D" ].each do |note|
      assert_match "Leave the ID's number out", assert_raises(Admin::Refused) { check.ask_again!(note, seen: waiting) }.message
    end
    assert_empty mei.verifications
  end

  test "one of each side is needed, that this coach uploaded, that arrived and is a photo" do
    front, back = upload("front"), upload("back")
    assert_equal "id_sides", refused { pictures.send!([ front ]) }
    assert_equal "id_sides", refused { pictures.send!([ front, upload("front") ]) }
    assert_equal "id_sides", refused { pictures.send!(nil) }
    theirs = Coach::IdPictures.new(coach_profiles(:daniel)).start!(side: "back", content_type: "image/png", byte_size: 10)[:id]
    assert_equal "media_missing", refused { pictures.send!([ front, theirs ]) }
    never = pictures.start!(side: "back", content_type: "image/jpeg", byte_size: 10)[:id]
    assert_equal "media_missing", refused { pictures.send!([ front, never ]) }
    assert_equal "file_type", refused { pictures.send!([ front, upload("back", start: "<html>".b) ]) }
    assert_empty waiting

    pictures.send!([ front, back ])
    assert_equal "waiting", pictures.send!([ back, front ])[:state]
    assert_equal "id_waiting", refused { pictures.send!([ front ]) }
    assert_equal "id_waiting", refused { upload("front") }
  end

  test "a server that stops just after staff decided leaves nothing behind" do
    stops = Class.new(StandardError)
    [ -> { check.ask_again!("Blurred", seen: waiting) }, -> { check.fine!(card: "nric", seen: waiting) } ].each do |press|
      send_both
      # Both are saved or neither: what staff decided, and that the pictures go.
      decided = -> { [ mei.reload.id_checked_at, mei.verifications.count, waiting.size ] }
      before = decided.call
      Coach::IdPictures.stub(:done_with, ->(*, **) { raise stops }) { assert_raises(stops, &press) }
      assert_equal before, decided.call

      Coach::IdPictures.stub(:delete_due, ->(*, **) { raise stops }) { assert_raises(stops, &press) }
      assert_equal [ [], 2 ], [ waiting, keys.size ]
      travel 1.hour
      assert_equal 2, Coach::IdPictures.clear!(now: Time.current)
      assert_empty keys
    end
  end

  test "another coach's uploads can't be sent, nor pictures while others were sent meanwhile" do
    daniels = Coach::IdPictures.new(coach_profiles(:daniel))
    id = daniels.start!(side: "back", content_type: "image/jpeg", byte_size: 5000)[:id]
    @store.put(IdPicture.find(id).key, byte_size: 5000, content_type: "image/jpeg")
    front = upload("front")
    assert_equal "media_missing", refused { pictures.send!([ front, id ]) }

    # Sent from the other phone while this one's files are looked at.
    back, others = upload("back"), [ upload("front"), upload("back") ]
    info = @store.method(:info)
    @store.define_singleton_method(:info) do |key|
      IdPicture.where(id: others).update_all(sent_at: Time.current)
      info.call(key)
    end
    assert_equal "id_waiting", refused { pictures.send!([ front, back ]) }
    assert_equal others.sort, waiting.sort
  end

  test "the row stays while its upload link works, so a file sent once more is deleted too" do
    send_both
    check.ask_again!("Blurred", seen: waiting)
    key = keys.first
    @store.put(key, byte_size: 5000, content_type: "image/jpeg")
    travel 16.minutes
    assert_equal 2, Coach::IdPictures.clear!(now: Time.current)
    assert_nil @store.info(key)
  end

  test "removing a coach with no payout waiting deletes them at once" do
    send_both
    Admin::CoachRemovals.remove(mei, reason: "Stopped answering", by: nina, now: Time.current)
    assert_equal [ [], 2 ], [ waiting, @store.deleted.size ]
  end

  test "what can't be uploaded" do
    assert_equal "id_sides", refused { pictures.start!(side: "middle", content_type: "image/jpeg", byte_size: 10) }
    assert_equal "file_type", refused { pictures.start!(side: "front", content_type: "image/svg+xml", byte_size: 10) }
    [ 0, IdPicture::MAX_BYTES + 1, "x" ].each { |size| assert_equal "file_size", refused { pictures.start!(side: "front", content_type: "image/jpeg", byte_size: size) } }
    Coach::IdPictures::TRIES.times { upload("front") }
    assert_equal "id_tries", refused { upload("front") }
    travel 25.hours
    upload("front")
  end

  test "closing the account deletes them when no payout waits" do
    send_both
    sent = keys
    close
    assert_equal sent.sort, @store.deleted.sort
    assert_empty waiting
  end

  test "closing keeps them while the first payout waits, and staff's button deletes them" do
    owed
    send_both
    assert_match "HiCoach keeps the pictures of your ID until it has checked them, then deletes them.", Identity::CloseAccount.new(mei.user, now: Time.current).call.to_json
    close
    Coach::IdPictures.clear!(now: Time.current)
    assert_equal 2, waiting.size
    assert_match "The pictures are on their page.", Coach::CloseAccount.new(mei.reload, now: Time.current).unpaid.sole.line
    check.fine!(card: "nric", seen: waiting)
    assert_equal 2, @store.deleted.size
  end

  test "removing the coach: kept while money waits, and deleted by the daily job once none does" do
    owed
    send_both
    Admin::CoachRemovals.remove(mei, reason: "Stopped answering", by: nina, now: Time.current)
    assert_equal 2, waiting.size
    CoachEarning.where(coach_profile: mei).delete_all
    travel 1.day
    ClearIdPicturesJob.perform_now
    assert_equal [ [], 2, 2 ], [ waiting, @store.deleted.size, Disposal.find_by!(kind: "id_pictures").deleted ]
  end

  test "the daily job: uploads never sent go after a day, and what the bucket couldn't delete is tried again" do
    front = upload("front")
    travel 23.hours
    assert_equal 0, Coach::IdPictures.clear!(now: Time.current)
    travel 2.hours
    assert_equal 1, Coach::IdPictures.clear!(now: Time.current)
    assert_not IdPicture.exists?(front)

    send_both
    travel 1.hour
    @store.define_singleton_method(:delete) { |_| raise MediaStore::Unavailable, "down" }
    check.fine!(card: "nric", seen: waiting)
    assert_equal [ 0, 2 ], [ waiting.size, keys.size ]
    @store.singleton_class.remove_method(:delete)
    assert_equal 2, Coach::IdPictures.clear!(now: Time.current)
    assert_empty keys
  end

  test "kept for a time after the check, should Joshua want that: out of sight at once, deleted after it, and closing changes nothing" do
    send_both
    Coach::IdPictures.done_with(mei, now: Time.current, kept: 30.days)
    assert_empty waiting
    close
    travel 29.days
    Coach::IdPictures.clear!(now: Time.current)
    assert_equal [ 2, [] ], [ keys.size, @store.deleted ]
    travel 2.days
    assert_equal 2, Coach::IdPictures.clear!(now: Time.current)
    assert_equal 2, @store.deleted.size
  end

  test "pictures that wait are never deleted for their age" do
    send_both
    travel 60.days
    Coach::IdPictures.clear!(now: Time.current)
    assert_equal 2, waiting.size
  end

  test "an ID ticked on the coach's page deletes them too" do
    send_both
    Admin::Verification.new(mei, by: nina).give!("Saw both in person", id: true, certificate: true)
    assert_equal [ 0, 2 ], [ waiting.size, @store.deleted.size ]
  end

  test "a live server without a bucket for IDs takes none, and never uses the other bucket" do
    was = ENV.delete("HICOACH_STAGING")
    Rails.stub(:env, ActiveSupport::EnvironmentInquirer.new("production")) do
      assert_nil MediaStore.for_ids
      assert_error_reported(MediaStore::Unavailable) { assert_equal "media_unavailable", refused { upload("front") } }
      ENV["HICOACH_STAGING"] = "1"
      assert_same @store, MediaStore.for_ids
    end
  ensure
    ENV["HICOACH_STAGING"] = was
  end
end
