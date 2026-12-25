require "test_helper"
require_relative "admin_test_helper"

# Every admin page warns while the card holds check is late (decided by Joshua, 9 Dec 2026): a
# lesson can end up unpaid only when that check isn't running.
class AdminHoldsWarningTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  NOW = "2026-12-12 08:45".freeze

  def warning_on_a_page(at: NOW)
    travel_to(t(at)) { get admin_staff_index_path }
    assert_response :ok
    CGI.unescapeHTML(response.body)[/Card holds [^<]*/]
  end

  def checked(at) = JobRun.finished!(CardHoldsJob::RUN_NAME, at: t(at))

  test "with payments on: warned while the check is 30 minutes late or more, or has never run" do
    sign_in_staff
    with_payments do
      assert_equal "Card holds haven't been checked yet: lessons may go unheld.", warning_on_a_page

      checked("2026-12-12 08:40")
      assert_nil warning_on_a_page
      assert_nil warning_on_a_page(at: "2026-12-12 09:09")
      assert_equal "Card holds last checked 30 min ago: lessons may go unheld.", warning_on_a_page(at: "2026-12-12 09:10")
      assert_equal "Card holds last checked 2 h ago: lessons may go unheld.", warning_on_a_page(at: "2026-12-12 11:05")
      assert_equal "Card holds last checked 3 days ago: lessons may go unheld.", warning_on_a_page(at: "2026-12-15 09:00")
    end
  end

  # While Airwallex gives no answer and many lessons wait, one check can take over half an hour: the jobs run.
  test "while a check is going and takes long, the line says so, and why" do
    sign_in_staff
    with_payments do
      checked("2026-12-12 08:40")
      JobsHealth.stub(:slow?, ->(job) { job == CardHoldsJob }) do
        assert_nil warning_on_a_page(at: "2026-12-12 09:09")
        assert_equal "Card holds last checked 33 min ago. The check is running now but takes long, usually because Airwallex doesn't answer: " \
                     "lessons may go unheld until it does.", warning_on_a_page(at: "2026-12-12 09:13")
      end
    end
  end

  test "with payments off there are no holds to check, so no warning" do
    sign_in_staff
    assert_nil warning_on_a_page
  end

  test "the sign-in page doesn't show it" do
    with_payments do
      get admin_sign_in_path
      assert_not_includes response.body, "Card holds"
    end
  end
end
