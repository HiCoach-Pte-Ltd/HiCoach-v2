# The morning, the afternoon and the evening, by the hour something starts. The one meaning the coach's charts
# ("Lost to weather, by time of day", "Busy and empty hours") and the booking page share (spec, "Weather patterns").
module DayParts
  Part = Data.define(:name, :hours, :note)
  ALL = [ Part.new(name: "Morning", hours: 0...12, note: "before 12 pm"),
          Part.new(name: "Afternoon", hours: 12...17, note: "12 pm to 5 pm"),
          Part.new(name: "Evening", hours: 17...24, note: "after 5 pm") ].freeze

  def self.at(hour) = ALL.find { _1.hours.cover?(hour) }
end
