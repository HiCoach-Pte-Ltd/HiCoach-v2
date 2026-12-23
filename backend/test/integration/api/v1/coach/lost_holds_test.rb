require "test_helper"

# Daniel chooses what happens to Sarah's lesson on Tue 15 Dec, 10 am, whose hold was lost the day before.
class CoachLostHoldsApiTest < ActionDispatch::IntegrationTest
  LINE = "Sarah's card can't be held for this lesson any more (S$80). If you teach it, the card is tried again at the end, " \
         "and you're paid once the money arrives. If you call it off, Sarah isn't charged and you get no penalty point.".freeze

  def sarah = users(:sarah_koh)
  def path = "/api/v1/coach/lessons/#{@lesson.id}"

  setup do
    @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
    @lost = CardPayment.create!(lesson: @lesson, payer: sarah, payment_card: give_card(sarah), amount_cents: 8000, status: "released",
                                held_at: t("2026-12-12 08:45"), settled_at: t("2026-12-14 15:00"))
    travel_to(t("2026-12-14 15:05")) { Payments::AskCoach.new(@lesson, @lost).call }
  end

  def post_answer(answer, as: :daniel)
    with_payments { travel_to(t("2026-12-14 16:00")) { post "#{path}/lost_hold/#{answer}", headers: auth(as) } }
  end

  test "the lesson and the requests list show it with its two sentences, and it counts as waiting" do
    with_payments do
      travel_to(t("2026-12-14 16:00")) do
        get path, headers: auth(:daniel)
        assert_equal({ "answer_by" => "2026-12-15T10:00:00+08:00", "line" => LINE,
                       "answer_by_line" => "Answer by Tue 15 Dec, 10:00 am. If you don't, the lesson stays on." },
                     response.parsed_body["lost_hold"])
        assert_equal "Sarah's card can't be held for this lesson any more.", response.parsed_body.dig("payment", "note")

        get "/api/v1/coach/requests", headers: auth(:daniel)
        entry = response.parsed_body["lost_holds"].sole
        assert_equal [ @lesson.id, LINE, "2026-12-15T10:00:00+08:00" ], [ entry.dig("lesson", "id"), entry["line"], entry["answer_by"] ]
      end
    end
  end

  test "teaching it keeps the lesson, and the other answer then is refused" do
    post_answer("agree")
    assert_response :ok
    assert_equal [ nil, nil ], response.parsed_body.values_at("lost_hold", "cancellation")
    assert_equal "Sarah's card isn't held. It's tried again when the lesson ends, and you're paid once the money arrives.",
                 response.parsed_body.dig("payment", "note")
    with_payments { assert_same_when_sent_again(at: t("2026-12-14 16:01")) }
    post_answer("decline")
    assert_response :conflict
    assert_equal "not_waiting", response.parsed_body.dig("error", "code")
  end

  test "calling it off cancels the lesson" do
    post_answer("decline")
    assert_response :ok
    assert_equal [ "failed_hold", "coach", nil ], response.parsed_body["cancellation"].values_at("reason", "cancelled_by", "charged_line")
    with_payments { assert_same_when_sent_again(at: t("2026-12-14 16:01")) }
  end

  test "another coach cannot answer" do
    post_answer("decline", as: :other_coach)
    assert_response :not_found
    assert_equal "confirmed", @lesson.reload.status
  end
end
