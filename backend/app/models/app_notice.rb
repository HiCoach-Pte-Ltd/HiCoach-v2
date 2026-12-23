# The line on top of every screen of the app on one kind of phone (spec, "The app", "The line on top"), for the
# versions up to to_version, or for all when that is empty. Use AppVersion to read and change it.
class AppNotice < ApplicationRecord
  belongs_to :written_by, class_name: "User"
end
