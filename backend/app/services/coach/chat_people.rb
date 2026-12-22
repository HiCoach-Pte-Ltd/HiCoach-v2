module Coach
  # Starting a chat: the people the coach may write to (Chat::People), found by their own name or a
  # child's, sorted by name. conversation_id is the chat the coach already has with them, if any. Someone
  # whose account is closed or switched off isn't here, as nothing can be sent to them; a chat the coach
  # had with them stays in Messages.
  class ChatPeople
    LIMIT = 50

    def initialize(coach_profile, query:)
      @coach = coach_profile
      @query = query.to_s.squish.downcase
    end

    def call
      people = Chat::People.new(@coach)
      users = User.where(id: people.ids).where.not(id: Identity::Access.shut.select(:id)).to_a
      users = users.select { |user| [ user.name, *people.child_names(user.id) ].any? { _1.downcase.include?(@query) } } if @query.present?
      users = users.sort_by { [ _1.name.downcase, _1.id ] }.first(LIMIT)
      chats = @coach.conversations.where(person_id: users.map(&:id)).pluck(:person_id, :id).to_h
      { people: users.map { { id: _1.id, name: _1.name, line: people.line(_1.id), conversation_id: chats[_1.id] } } }
    end
  end
end
