module Import
  module V1
    # Chat text: v1's chats between one coach and one student become v2's one chat for that coach and
    # person, with their messages (docs/superpowers/plans/2026-12-12-v1-import.md, piece 9;
    # docs/migration/v1-findings.md, section 3, "Chats"). Runs after People, Coaches and Students.
    # Text only: v1's photos and videos are not carried (decision 20).
    #
    # Chats left out, with the reason code the report counts:
    #   not_two_people              one person, or three or more (a person listed twice counts once)
    #   chat_with_staff             one of the two is a v1 admin who was not moved: v2 has no such chat
    #   person_not_moved            piece 1 left one of the two logins out
    #   not_a_coach_and_a_student   neither can be the coach with the other as the student
    #   coach_and_student_both_ways each is a coach and a student, so who coached whom can't be told
    #   no_messages_to_move         none of its messages is carried
    # Joined, not written: same_two_people_as_another_chat. The pair's chats become one, in time order.
    #
    # Messages left out:
    #   chat_not_moved         its chat was left out for one of the reasons above
    #   no_text                no words: v1 sent a photo or a video alone
    #   older_than_two_years   v2 keeps chat text for 2 years (Retention::CHAT_FOR) and would delete it
    #                          the next day
    #   sender_not_in_chat     written by someone who is not one of the two
    #
    # A message over v2's 2,000 characters is written as several, cut at a space, in order (note
    # long_message_split). Each side's "read up to" is the latest time v1 says they saw a message. A
    # chat one person had hidden in v1 (it came back with the next message) is in both lists in v2
    # (note hidden_for_one_person).
    #
    # No chat is marked as waiting for the coach and no reply time is recorded, so v1's history is not
    # on the admin panel's "not answering" list and not in a coach's response time: both start with v2.
    # Recommended: Claude's choice, 21 Dec 2026.
    #
    # shortcut: a pair that already has a chat in v2 before the import stops the run on the unique
    # index, with nothing written. Only staff sign in to v2 before the import; join the chats if a
    # rehearsal ever stops there.
    class Chats
      CHATS = "SELECT id, created_at FROM conversations ORDER BY created_at, id".freeze
      PEOPLE = "SELECT conversation_id, user_id, bool_or(deleted) AS hidden FROM participants GROUP BY conversation_id, user_id".freeze
      MESSAGES = "SELECT id, conversation_id, sender_id, content, created_at FROM messages ORDER BY created_at, id".freeze
      SEEN = <<~SQL.freeze
        SELECT m.conversation_id, r.user_id, max(r.seen_at) AS seen_at
        FROM message_reads r JOIN messages m ON m.id = r.message_id
        WHERE r.seen_at IS NOT NULL GROUP BY m.conversation_id, r.user_id
      SQL
      # A long message is cut at a space where it has one.
      PART = /.{1,#{Message::MAX_LENGTH}}(?=\s|\z)|.{1,#{Message::MAX_LENGTH}}/m

      Pair = Data.define(:coach_profile_id, :coach_user_id, :person_id)

      def call(report)
        @now = Time.current
        @records = []
        chats = Source.rows(CHATS)
        pairs, skipped, hidden = pairs(chats)
        written = messages(report, chats, pairs, skipped)

        moved = pairs.slice(*written.keys)
        new_ids = moved.values.uniq.index_with { SecureRandom.uuid }
        skipped.merge!(pairs.except(*written.keys).transform_values { "no_messages_to_move" })
        write(chats, moved, new_ids, written)

        record("conversations", moved.transform_values { new_ids[_1] }, skipped, v2_table: "conversations")
        @records.each_slice(1000) { V1Import.insert_all!(_1) }
        report.add("chats", in_v1: chats.size, written: new_ids.size, skipped: skipped.values.tally,
                            joined: { "same_two_people_as_another_chat" => moved.size - new_ids.size }.reject { |_, n| n.zero? },
                            notes: { "hidden_for_one_person" => (hidden & moved.keys).size }.reject { |_, n| n.zero? })
      end

      private

      # v1 chat id => the coach and the person it is between, for the chats that can move; the reason
      # for each that can't; and the chats somebody had hidden.
      def pairs(chats)
        people = Source.rows(PEOPLE).group_by { _1["conversation_id"] }
        logins = V1Import.where(v1_table: "users").pluck(:v1_id, :v2_id, :skip_reason).to_h { [ _1, [ _2, _3 ] ] }
        profile_of = owners("coaches", "coach_profiles")
        student = owners("students", "learners")

        pairs = {}
        skipped = {}
        chats.each do |chat|
          users = (people[chat["id"]] || []).map { _1["user_id"] }
          found = pair(users, logins, profile_of, student)
          found.is_a?(Pair) ? pairs[chat["id"]] = found : skipped[chat["id"]] = found
        end
        [ pairs, skipped, people.select { |_, rows| rows.any? { truthy?(_1["hidden"]) } }.keys ]
      end

      # v1 login id => the v2 row its coach or student row became.
      def owners(v1_table, v2_table)
        moved = V1Import.where(v1_table:, v2_table:).pluck(:v1_id, :v2_id).to_h
        Source.rows("SELECT id, user_id FROM #{v1_table} ORDER BY created_at, id").filter_map { [ _1["user_id"], moved[_1["id"]] ] if moved[_1["id"]] }.to_h
      end

      def pair(users, logins, profile_of, student)
        return "not_two_people" unless users.size == 2
        return "chat_with_staff" if users.any? { logins.dig(_1, 1) == "staff_account" }
        return "person_not_moved" unless users.all? { logins.dig(_1, 0) }

        ways = [ users, users.reverse ].select { |coach, person| profile_of[coach] && student[person] }
        return "not_a_coach_and_a_student" if ways.empty?
        return "coach_and_student_both_ways" if ways.size == 2

        coach, person = ways.first
        Pair.new(coach_profile_id: profile_of[coach], coach_user_id: logins[coach].first, person_id: logins[person].first)
      end

      # Works out which messages are carried. Returns v1 chat id => its rows to write, each
      # [v1 message, sent_by, sender's v2 id, the parts of its text].
      def messages(report, chats, pairs, chat_skipped)
        rows = Source.rows(MESSAGES)
        logins = V1Import.where(v1_table: "users", v2_table: "users").pluck(:v1_id, :v2_id).to_h
        known = chats.to_set { _1["id"] }
        oldest = @now - Retention::CHAT_FOR
        written = Hash.new { |hash, chat| hash[chat] = [] }
        skipped = {}
        rows.each do |row|
          pair = pairs[row["conversation_id"]]
          sender = logins[row["sender_id"]]
          parts = row["content"].to_s.scan(PART).map(&:strip).reject(&:empty?)
          reason = if pair.nil? then "chat_not_moved"
          elsif parts.empty? then "no_text"
          elsif utc(row["created_at"]) < oldest then "older_than_two_years"
          elsif [ pair.coach_user_id, pair.person_id ].exclude?(sender) then "sender_not_in_chat"
          end
          next skipped[row["id"]] = reason if reason

          written[row["conversation_id"]] << [ row, sender == pair.coach_user_id ? "coach" : "student", sender, parts ]
        end
        @first_ids = written.values.flatten(1).to_h { |row, *| [ row["id"], SecureRandom.uuid ] }
        record("messages", @first_ids, skipped, v2_table: "messages")
        report.add("messages", in_v1: rows.size, written: @first_ids.size, skipped: skipped.values.tally,
                               notes: { "long_message_split" => written.values.flatten(1).count { _1.last.size > 1 },
                                        "in_a_chat_v1_no_longer_has" => rows.count { !known.include?(_1["conversation_id"]) } }.reject { |_, n| n.zero? })
        written
      end

      def write(chats, moved, new_ids, written)
        seen = Source.rows(SEEN).group_by { _1["conversation_id"] }
        made_at = chats.to_h { [ _1["id"], utc(_1["created_at"]) ] }
        users = V1Import.where(v1_table: "users", v2_table: "users").pluck(:v2_id, :v1_id).group_by(&:first).transform_values { |list| list.map(&:last) }
        conversations = moved.group_by { _2 }.map do |pair, list|
          ids = list.map(&:first)
          read = ->(user_id) { ids.flat_map { seen[_1] || [] }.select { users[user_id].include?(_1["user_id"]) }.filter_map { utc(_1["seen_at"]) }.max }
          { id: new_ids[pair], coach_profile_id: pair.coach_profile_id, person_id: pair.person_id,
            last_message_at: ids.flat_map { written[_1] }.map { utc(_1.first["created_at"]) }.max,
            coach_read_at: read.call(pair.coach_user_id), person_read_at: read.call(pair.person_id),
            created_at: ids.map { made_at[_1] }.min, updated_at: @now }
        end
        conversations.each_slice(1000) { Conversation.insert_all!(_1) }

        lines = moved.flat_map do |chat, pair|
          written[chat].flat_map do |row, sent_by, sender_id, parts|
            at = utc(row["created_at"])
            # The parts of a cut message keep their order: each a millionth of a second after the last.
            parts.each_with_index.map do |body, i|
              { id: i.zero? ? @first_ids[row["id"]] : SecureRandom.uuid, conversation_id: new_ids[pair], sent_by:, sender_id:, body:,
                created_at: at + i * 0.000001r, updated_at: at }
            end
          end
        end
        lines.each_slice(1000) { Message.insert_all!(_1) }
      end

      def record(v1_table, written, skipped, v2_table:)
        @records.concat(written.map { |v1_id, v2_id| { v1_table:, v1_id:, v2_table:, v2_id:, skip_reason: nil, created_at: @now } })
        @records.concat(skipped.map { |v1_id, reason| { v1_table:, v1_id:, v2_table: nil, v2_id: nil, skip_reason: reason, created_at: @now } })
      end

      def truthy?(value) = [ true, "t", "true" ].include?(value)

      # v1 keeps times in UTC with no zone.
      def utc(text) = text && ActiveSupport::TimeZone["UTC"].parse(text.to_s).in_time_zone
    end
  end
end
