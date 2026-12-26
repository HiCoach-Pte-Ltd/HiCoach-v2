module Coach
  # The badge students see on a coach (spec, "Decisions of 21 Dec 2026", "The badge"): "Verified Coach" once
  # HiCoach staff have checked an ID and a coaching certificate, "ID checked" with the ID alone, none before.
  # One answer for hicoach.app and the app. Staff set it on the coach's admin page (Admin::Verification).
  #
  # label: the words; spoken: what a screen reader says for them; line: what tapping the badge says; seal: the
  # filled seal of a verified coach (docs/brand.md), or its outline for an ID alone.
  Badge = Data.define(:label, :spoken, :line, :seal) do
    # nil without a badge. line: false leaves the line out, for a list, which doesn't show it: it can read the coach's verifications.
    def self.for(coach, line: true)
      if coach.verified?
        # Verified under the old rule, or in the old app: nothing says what was checked, so neither does the line.
        checked = (coach.both_checked? ? "HiCoach has checked this coach's ID and coaching certificate." : "HiCoach has checked this coach.") if line
        new(label: "Verified Coach", spoken: "Verified coach", line: checked, seal: true)
      elsif coach.id_checked?
        new(label: "ID checked", spoken: "ID checked", line: "HiCoach has checked this coach's ID.", seal: false)
      end
    end
  end
end
