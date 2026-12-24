# A photo or PDF one side adds to a disagreement about a lesson, or a place in a class, to show what happened (spec, "Weather
# reports, coach no-show and contests", Joshua, 11 Dec 2026). The row is made when the upload link is
# given; the file counts, and the other side and HiCoach can open it, once it is sent
# (disagreement, attached_at). The file itself is in the media bucket under key. Nobody takes one back;
# ClearDisagreementFilesJob deletes it after KEPT.
class DisagreementFile < ApplicationRecord
  TYPES = { "image/jpeg" => "jpg", "image/png" => "png", "application/pdf" => "pdf" }.freeze
  MAX_BYTES = 10.megabytes
  # Each side's files on one disagreement.
  MAX_EACH_SIDE = 5
  MAX_NAME = 120
  KEPT = 2.years

  include ForLessonOrClass

  belongs_to :disagreement, optional: true
  belongs_to :uploaded_by, class_name: "User"

  validates :side, inclusion: { in: Disagreement::SIDES }
  validates :content_type, inclusion: { in: TYPES.keys }
  validates :key, :name, presence: true
  validate :for_one_thing

  def pdf? = content_type == "application/pdf"
end
