module Reviews
  # Staff look at a report and leave the review as it is (the admin panel's screens are piece 5b's): it and
  # every other open report of the same review close as "left", with who and when, since staff decide about
  # the review once. The review keeps showing, and a later report of it opens a new one. A report already
  # closed is left as it is, and so are the others then.
  module Leave
    def self.call(report:, staff:, now:)
      report.review.with_lock do
        if report.reload.handled_at.nil?
          report.review.reports.open.update_all(handled_at: now, handled_by_id: staff.id, outcome: "left", updated_at: now)
        end
      end
      report.reload
    end
  end
end
