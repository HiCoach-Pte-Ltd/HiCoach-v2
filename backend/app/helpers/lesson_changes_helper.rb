# What staff changed about a lesson (LessonChange), in words for the admin panel.
module LessonChangesHelper
  def lesson_change_words(change)
    was, became = change.was, change.became
    starts, ends = %w[starts_at ends_at].map { |key| [ was, became ].map { Time.zone.parse(_1[key]) } }
    lengths = ends.zip(starts).map { |to, from| ((to - from) / 60).to_i }
    parts = []
    parts << starts.map { sg_time(_1) }.join(" to ") if starts.uniq.many?
    parts << lengths.map { Copy.duration(_1) }.join(" to ") if lengths.uniq.many?
    places = [ was, became ].map { Places.words(_1["location_name"], _1["location_detail"]) || "no place" }
    parts << places.join(" to ") if places.uniq.many?
    charges = [ was, became ].map { _1["surcharge_cents"].to_i }
    parts << "distance charge #{charges.map { Copy.money(_1) }.join(' to ')}" if charges.uniq.many?
    parts.any? ? parts.join("; ") : "the court or meeting point"
  end
end
