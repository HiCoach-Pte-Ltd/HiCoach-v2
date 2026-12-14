module Reviews
  # Staff look at a coach's report and leave the review as it is (the admin panel's screens are piece
  # 5b's): the report closes as "left", with who and when. The review keeps showing, and a later report of
  # it opens a new one. A report already closed is left as it is.
  module Leave
    def self.call(report:, staff:, now:)
      ReviewReport.where(id: report.id).open.update_all(handled_at: now, handled_by_id: staff.id, outcome: "left", updated_at: now)
      report.reload
    end
  end
end
