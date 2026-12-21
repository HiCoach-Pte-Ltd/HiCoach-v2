# The oldest version of the app still supported on one platform. Use AppVersion to read and change it.
class OldestAppVersion < ApplicationRecord
  belongs_to :changed_by, class_name: "User"
end
