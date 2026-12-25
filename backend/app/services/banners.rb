# Staff putting up and taking down Find a coach's banners (spec, "Find a coach, 14 Dec 2026", choice 13; slice
# 11, piece 10). The image goes through the backend to MediaStore (staff upload it from the admin page), so its
# type is checked from its first bytes, not from what the browser says.
module Banners
  # The first bytes of each kind of image a banner can be; browsers show both.
  TYPES = { "image/jpeg" => [ "jpg", "\xFF\xD8\xFF".b ], "image/png" => [ "png", "\x89PNG".b ] }.freeze
  MAX_BYTES = 5.megabytes
  ALT_MAX = 200
  # A page on hicoach.app, typed as its whole address or as its path.
  SITE = %r{\Ahttps://(www\.)?hicoach\.app(?=/|\z)}

  # image: the uploaded file (anything with read). press: the form's own id (AdminFormsHelper#press_field), which
  # becomes the banner's: the same form sent twice puts up one. Returns the banner.
  def self.create!(image:, alt_text:, link:, starts_on:, ends_on:, staff:, press: nil, store: MediaStore.current)
    alt_text = alt_text.to_s.squish
    raise Admin::Refused.new("Add the image.", field: :image) unless image.respond_to?(:read)
    raise Admin::Refused.new("Write what the image shows, for people who can't see it.", field: :alt_text) if alt_text.empty?
    raise Admin::Refused.new("Keep what the image shows to #{ALT_MAX} characters.", field: :alt_text) if alt_text.length > ALT_MAX

    first = day(starts_on, "first", :starts_on)
    last = day(ends_on, "last", :ends_on)
    raise Admin::Refused.new("The last day can't be before the first day.", field: :ends_on) if last < first

    path = link_path(link)
    data = image.read(MAX_BYTES + 1).to_s.b
    raise Admin::Refused.new("The image is bigger than 5 MB.", field: :image) if data.bytesize > MAX_BYTES

    content_type, (extension, _) = TYPES.find { |_, (_, start)| data.start_with?(start) }
    raise Admin::Refused.new("The image must be a JPEG or PNG.", field: :image) unless content_type
    raise Admin::Refused, "Images can't be saved right now. Try again later." unless store

    key = "banners/#{SecureRandom.uuid}.#{extension}"
    store.write(key, data, content_type: content_type)
    Banner.create!(id: press, image_key: key, alt_text: alt_text, link_path: path, starts_on: first, ends_on: last, created_by: staff)
  rescue ActiveRecord::RecordNotUnique
    # The first press's banner stands; this one's copy of the image goes.
    drop_image(key, store)
    Banner.find(press)
  rescue MediaStore::Unavailable => e
    Rails.error.report(e, handled: true)
    raise Admin::Refused, "Images can't be saved right now. Try again later."
  end

  # Takes the banner down and deletes its image; a file that can't be deleted now is left in the bucket.
  def self.remove!(banner, store: MediaStore.current)
    banner.destroy!
    drop_image(banner.image_key, store)
  end

  # "https://hicoach.app/explore?sport=tennis" or "/explore?sport=tennis" -> "/explore?sport=tennis"; blank -> nil.
  def self.link_path(link)
    link = link.to_s.strip
    return if link.empty?

    path = link.sub(SITE, "")
    path = "/" if path.empty?
    unless path.start_with?("/") && !path.start_with?("//") && !path.match?(/[\s\\]/) && path.length <= 300
      raise Admin::Refused.new("The link must be a page on hicoach.app.", field: :link)
    end

    path
  end

  def self.day(value, which, field)
    Date.iso8601(value.to_s)
  rescue ArgumentError
    raise Admin::Refused.new("Pick the #{which} day.", field: field)
  end

  def self.drop_image(key, store)
    store&.delete(key)
  rescue MediaStore::Unavailable => e
    Rails.error.report(e, handled: true)
  end
  private_class_method :day, :drop_image
end
