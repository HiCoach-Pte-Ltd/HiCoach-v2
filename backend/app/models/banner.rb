# A promotion banner at the top of Find a coach (spec, "Find a coach, 14 Dec 2026", choice 13; slice 11, piece
# 10). Put up and taken down only by Banners (the admin panel); which one shows is Explore::Banner's.
class Banner < ApplicationRecord
  belongs_to :created_by, class_name: "User", optional: true

  # Inside its first and last day, Singapore time.
  scope :live_on, ->(day) { where(starts_on: ..day, ends_on: day..) }
end
