# Every day: the photos and PDFs sent with a disagreement are deleted 2 years after they were sent
# (docs/data-retention.md, Joshua, 11 Dec 2026), and uploads never sent with one after a day.
class ClearDisagreementFilesJob < ApplicationJob
  queue_as :default

  def perform
    deleted = Disagreements::Files.clear_old!(now: Time.current)
    Disposal.record!({ disagreement_files: deleted }, at: Time.current) if deleted
  end
end
