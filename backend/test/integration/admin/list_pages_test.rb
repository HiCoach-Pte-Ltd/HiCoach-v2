require "test_helper"
require_relative "admin_test_helper"

# A list of the panel opened in full comes a page at a time, however long it gets (BaseController#in_pages).
class AdminListPagesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup do
    sign_in_staff
    @lessons = Array.new(5) do |day|
      create_confirmed(learner: :chloe, payer: users(:lisa), status: "completed", starts_at: t("2026-12-0#{day + 1} 10:00"), ends_at: t("2026-12-0#{day + 1} 11:00"))
    end
  end

  # What each page of the list says under it, from the page `path` on by "Older", and every row met on the way.
  def read_through(path, label)
    said, rows = [], []
    stub_const(Admin::BaseController, :ROWS_A_PAGE, 2) do
      while path
        get path
        assert_response :ok
        rows.concat(css_select("[aria-label='#{label}'] tbody tr").map { _1.text.squish })
        said << css_select(".admin-hint").map { _1.text.squish }.grep(/ of 5\./).sole
        path = css_select("a[rel=next]").first&.[]("href")
      end
    end
    [ said, rows ]
  end

  SAID = [ "1 to 2 of 5. Older", "3 to 4 of 5. Newer · Older", "5 to 5 of 5. Newer" ].freeze

  test "decided disagreements, disputes that are over and what was paid since are read page by page, each row once" do
    # All at one moment: the order still puts no row on two pages.
    at = t("2026-12-10 09:00")
    card = give_card(users(:lisa))
    @lessons.each_with_index do |lesson, i|
      Disagreement.create!(lesson: lesson, opened_by: users(:lisa), side: "student", reason: "Reason #{i}", opened_at: at, decided_at: at,
                           decided_by: users(:priya), outcome: "unchanged", decision: "Both agree.")
      UnpaidCharge.create!(lesson: lesson, payer: users(:lisa), amount_cents: 8000 + i, reason: "declined", paid_at: at)
      payment = CardPayment.create!(lesson: lesson, payer: users(:lisa), payment_card: card, amount_cents: 8000, charged_cents: 8000, status: "charged", intent_id: "int_#{i}")
      CardDispute.create!(card_payment: payment, airwallex_id: "dst_#{i}", stage: "CHARGEBACK", status: "WON", amount_cents: 8000, opened_at: at, updated_at: at)
    end
    { admin_disagreements_path(decided: "all") => "Decided", admin_disputes_path(over: "all") => "Disputes that are over",
      admin_unpaid_lessons_path(paid: "all") => "Paid since" }.each do |path, label|
      said, rows = read_through(path, label)
      assert_equal SAID, said, label
      assert_equal 5, rows.uniq.size, label
    end
  end

  test "a page past the end, or one that isn't a number, opens a page that is there; a short list says nothing" do
    @lessons.each { UnpaidCharge.create!(lesson: _1, payer: users(:lisa), amount_cents: 8000, reason: "declined", paid_at: t("2026-12-10 09:00")) }
    stub_const(Admin::BaseController, :ROWS_A_PAGE, 2) do
      { "99999999999999999999" => SAID.last, "-1" => SAID.first, "x" => SAID.first }.each do |page, line|
        get admin_unpaid_lessons_path(paid: "all", page: page)
        assert_includes css_select(".admin-hint").map { _1.text.squish }, line, page
      end
      get admin_unpaid_lessons_path(paid: "all", page: { a: 1 })
      assert_response :ok
    end
    get admin_unpaid_lessons_path(paid: "all")
    assert_select "[aria-label='Paid since'] tbody tr", 5
    assert_select ".admin-hint", text: / of 5/, count: 0
  end
end
