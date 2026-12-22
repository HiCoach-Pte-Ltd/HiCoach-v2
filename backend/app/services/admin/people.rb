module Admin
  # Finding someone from the admin panel's search boxes: Coaches, Students, Lessons and All chats take the
  # same words.
  module People
    # Those in scope whose name, email or WhatsApp number has the query in it. A number is matched on its
    # digits, at least 3, so "9123 0001" finds +6591230001.
    def self.search(query, scope: User.all)
      like = "%#{User.sanitize_sql_like(query)}%"
      digits = query.gsub(/\D/, "")
      matches = scope.where("users.name ILIKE :q OR users.email ILIKE :q", q: like)
      digits.length >= 3 ? matches.or(scope.where("users.whatsapp_number LIKE ?", "%#{digits}%")) : matches
    end
  end
end
