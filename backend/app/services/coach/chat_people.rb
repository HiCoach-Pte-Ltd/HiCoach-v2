module Coach
  # Starting a chat: the people the coach may write to (Chat::People), found by their own name or a
  # child's, sorted by name. conversation_id is the chat the coach already has with them, if any. Someone
  # whose account is closed or switched off isn't here, as nothing can be sent to them; a chat the coach
  # had with them stays in Messages. Two with the same name say when their last lesson was (SameName). more: whether
  # there are others than the ones listed.
  class ChatPeople
    LIMIT = 50

    def initialize(coach_profile, query:, now: Time.current)
      @coach = coach_profile
      @query = query.to_s.squish.downcase
      @now = now
    end

    def call
      people = Chat::People.new(@coach)
      users = User.where(id: people.ids).where.not(id: Identity::Access.shut.select(:id)).to_a
      users = users.select { |user| [ user.name, *people.child_names(user.id) ].any? { _1.downcase.include?(@query) } } if @query.present?
      rows = users.sort_by { [ _1.name.downcase, _1.id ] }.map { { payer_id: _1.id, name: _1.name, line: people.line(_1.id) } }
      rows = SameName.tell_apart(rows, @coach, by: :payer_id, now: @now) { _1.values_at(:name, :line) }.first(LIMIT)
      chats = @coach.conversations.where(person_id: rows.pluck(:payer_id)).pluck(:person_id, :id).to_h
      { people: rows.map { { id: _1[:payer_id], **_1.slice(:name, :line), conversation_id: chats[_1[:payer_id]] } }, more: users.size > LIMIT }
    end
  end
end
