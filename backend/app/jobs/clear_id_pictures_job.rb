# Every day: pictures of a coach's ID that nobody needs any more and the bucket couldn't delete at once, and uploads that were
# never sent (Coach::IdPictures).
class ClearIdPicturesJob < ApplicationJob
  queue_as :default

  def perform
    deleted = Coach::IdPictures.clear!(now: Time.current)
    Disposal.record!({ id_pictures: deleted }, at: Time.current) if deleted
  end
end
