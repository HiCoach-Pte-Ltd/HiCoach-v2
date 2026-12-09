# A link a parent sends to add another parent of their child (spec, "Parents and children",
# 9 Dec 2026). It works once and until expires_at. The address carries a random code and nothing
# personal (LinkCode: hicoach.app/parent/K7QM4-XP2RD).
class ParentInvite < ApplicationRecord
  include LinkCode

  belongs_to :learner
  belongs_to :invited_by, class_name: "User"
  belongs_to :used_by, class_name: "User", optional: true

  def url = WebAddress.url("parent/#{display_code}")
end
