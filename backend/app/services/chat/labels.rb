module Chat
  # When a message was sent, as the chat screens say it (Singapore time).
  module Labels
    # In the list of chats: "9:12 am" for today, "Yesterday", "Mon" for the six days before that,
    # then "5 Dec" (and "5 Dec 2025" for another year).
    def self.short(time, now)
      day = time.in_time_zone.to_date
      today = now.in_time_zone.to_date
      if day == today then Copy.time(time)
      elsif day == today - 1 then "Yesterday"
      elsif day > today - 7 && day < today then Copy.weekday_short(day.cwday)
      else day.strftime(day.year == today.year ? "%-d %b" : "%-d %b %Y")
      end
    end

    # Above a day's messages: "Today", "Yesterday", then "Sat 5 Dec" (and "Fri 5 Dec 2025").
    def self.day(time, now)
      day = time.in_time_zone.to_date
      today = now.in_time_zone.to_date
      if day == today then "Today"
      elsif day == today - 1 then "Yesterday"
      else day.year == today.year ? Copy.day(day) : "#{Copy.day(day)} #{day.year}"
      end
    end
  end
end
