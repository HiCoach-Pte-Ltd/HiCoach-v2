require "test_helper"
require_relative "admin_test_helper"

# The dispute log in the admin panel (spec, "Weather reports, coach no-show and contests", Joshua,
# 11 Dec 2026): what Lisa and Daniel each wrote about Chloe's lesson, and HiCoach's decision.
class AdminDisagreementsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def lesson = lessons(:chloe_today)

  def disagreement
    @disagreement ||= Disagreements::Write.new(lesson, user: users(:lisa), side: "student", text: "Daniel left at 11:30.",
                                                       now: t("2026-12-12 12:30")).call
  end

  def page
    get admin_disagreements_path
    assert_response :ok
    CGI.unescapeHTML(response.body)
  end

  test "signed out, the page asks to sign in" do
    get admin_disagreements_path
    assert_redirected_to admin_sign_in_path
  end

  test "the page shows what each side wrote, and the bar counts it" do
    sign_in_staff
    assert_includes page, "No open disagreements."
    disagreement
    CoachEarning.create!(coach_profile: coach_profiles(:daniel), lesson: lesson, amount_cents: 7612, source: "lesson_charge",
                         earned_at: t("2026-12-12 12:00"))
    text = page
    [ "Disagreements (1)", "Chloe with Daniel Reyes, Sat 12 Dec 2026, 11:00 am", "Lisa Moh", "Daniel left at 11:30.",
      "S$76.12 waits for Daniel Reyes", "The coach hasn't answered yet." ].each { assert_includes text, _1 }
    assert_not_includes text, "Leave it as it is"
    assert_includes text, "Only staff named to approve payouts can decide."

    Disagreements::Write.new(lesson, user: users(:daniel), side: "coach", text: "We finished at 12.", now: t("2026-12-12 13:00")).call
    assert_includes page, "We finished at 12."
  end

  test "someone who approves payouts decides, and it moves to the decided ones" do
    sign_in_approver
    disagreement
    assert_includes page, "Leave it as it is"
    post decide_admin_disagreement_path(disagreement), params: { decision: " " }
    follow_redirect!
    assert_includes CGI.unescapeHTML(response.body), "Type why, in up to 1,000 characters."

    post decide_admin_disagreement_path(disagreement), params: { decision: "The chat shows the lesson ran to 12." }
    follow_redirect!
    text = CGI.unescapeHTML(response.body)
    [ "Decided: the lesson stays as it is. Both sides are told.", "No open disagreements.", "The chat shows the lesson ran to 12." ]
      .each { assert_includes text, _1 }
    assert_equal "unchanged", disagreement.reload.outcome
  end

  test "staff open the photos and PDFs each side sent" do
    MediaStore.current = MediaStore::Fake.new
    files = Disagreements::Files.new(lesson, user: users(:lisa), side: "student", now: t("2026-12-12 12:30"))
    id, unsent = Array.new(2) { files.start!(name: "court-booking.pdf", content_type: "application/pdf", byte_size: 2_000)[:id] }
    MediaStore.current.put(DisagreementFile.find(id).key, byte_size: 2_000, content_type: "application/pdf")
    Disagreements::Write.new(lesson, user: users(:lisa), side: "student", text: "Daniel left at 11:30.", file_ids: [ id ],
                                     now: t("2026-12-12 12:30")).call
    get file_admin_disagreements_path(id)
    assert_redirected_to admin_sign_in_path

    sign_in_staff
    assert_includes page, %(href="#{file_admin_disagreements_path(id)}">court-booking.pdf</a>)
    get file_admin_disagreements_path(id)
    assert_redirected_to "https://storage.example.test/#{DisagreementFile.find(id).key}?expires_in=300"
    get file_admin_disagreements_path(unsent)
    assert_response :not_found
  end

  test "other staff can't decide" do
    sign_in_staff
    post decide_admin_disagreement_path(disagreement), params: { decision: "No." }
    follow_redirect!
    assert_includes CGI.unescapeHTML(response.body), "Only staff named to approve payouts can decide"
    assert_not disagreement.reload.decided?
  end
end
