require "test_helper"

class OverlapTest < ActiveSupport::TestCase
  test "touching times do not overlap" do
    refute Overlap.overlaps?(t("2026-12-15 18:00"), t("2026-12-15 19:00"), t("2026-12-15 19:00"), t("2026-12-15 20:00"))
    refute Overlap.overlaps?(t("2026-12-15 19:00"), t("2026-12-15 20:00"), t("2026-12-15 18:00"), t("2026-12-15 19:00"))
  end

  test "an overlap under a minute does not count" do
    refute Overlap.overlaps?(t("2026-12-15 18:00"), t("2026-12-15 19:00") + 30, t("2026-12-15 19:00"), t("2026-12-15 20:00"))
    refute Overlap.overlaps?(t("2026-12-15 18:00"), t("2026-12-15 19:00") + 59, t("2026-12-15 19:00"), t("2026-12-15 20:00"))
  end

  test "an overlap of exactly one minute counts" do
    assert Overlap.overlaps?(t("2026-12-15 18:00"), t("2026-12-15 19:01"), t("2026-12-15 19:00"), t("2026-12-15 20:00"))
  end

  test "a partial overlap counts" do
    assert Overlap.overlaps?(t("2026-12-15 18:30"), t("2026-12-15 19:30"), t("2026-12-15 18:00"), t("2026-12-15 19:00"))
  end

  test "one time inside another counts, and the same time counts" do
    assert Overlap.overlaps?(t("2026-12-15 18:00"), t("2026-12-15 21:00"), t("2026-12-15 19:00"), t("2026-12-15 20:00"))
    assert Overlap.overlaps?(t("2026-12-15 18:00"), t("2026-12-15 19:00"), t("2026-12-15 18:00"), t("2026-12-15 19:00"))
  end

  test "times far apart do not overlap" do
    refute Overlap.overlaps?(t("2026-12-15 18:00"), t("2026-12-15 19:00"), t("2026-12-16 18:00"), t("2026-12-16 19:00"))
  end
end
