# The made-up chats of the made-up v1: who is in each, what was written and who saw it. Nobody here is real.
# The import's tests run at noon on 1 Mar 2027 in Singapore, so 2 years back is 1 Mar 2025.
module V1Database
  chat = ->(name, at) { { id: id("chat-#{name}"), creator_id: id(:nobody), created_at: at, updated_at: at } }
  add "conversations", [
    chat.call(:daniel_lisa, Time.utc(2024, 12, 1)),
    # The same two again: one chat in v2.
    chat.call(:daniel_lisa_second, Time.utc(2026, 12, 1)),
    # Maya is a v1 admin who coaches; Tom is listed twice.
    chat.call(:maya_tom, Time.utc(2026, 10, 1)),
    # Left out.
    chat.call(:ops_lisa, Time.utc(2026, 10, 1)),      # with HiCoach's staff
    chat.call(:group, Time.utc(2026, 10, 1)),         # three people
    chat.call(:alone, Time.utc(2026, 10, 1)),         # one person
    chat.call(:daniel_closed, Time.utc(2025, 12, 1)), # the student closed their account
    chat.call(:daniel_maya, Time.utc(2026, 10, 1)),   # two coaches
    chat.call(:ben_priya, Time.utc(2026, 10, 1)),     # each is a coach and a student
    chat.call(:daniel_chloe, Time.utc(2026, 10, 1))   # only a photo was sent
  ]

  stamps = { created_at: Time.utc(2026, 10, 1), updated_at: Time.utc(2026, 10, 1) }
  in_chat = ->(chat_name, person, **more) { { conversation_id: id("chat-#{chat_name}"), user_id: id(person) }.merge(stamps).merge(more) }
  add "participants", [
    in_chat.call(:daniel_lisa, :daniel), in_chat.call(:daniel_lisa, :lisa),
    # Lisa hid this one.
    in_chat.call(:daniel_lisa_second, :daniel), in_chat.call(:daniel_lisa_second, :lisa, deleted: true),
    in_chat.call(:maya_tom, :maya), in_chat.call(:maya_tom, :tom), in_chat.call(:maya_tom, :tom),
    in_chat.call(:ops_lisa, :staff), in_chat.call(:ops_lisa, :lisa),
    in_chat.call(:group, :daniel), in_chat.call(:group, :lisa), in_chat.call(:group, :tom),
    in_chat.call(:alone, :lisa),
    in_chat.call(:daniel_closed, :daniel), in_chat.call(:daniel_closed, :closed),
    in_chat.call(:daniel_maya, :daniel), in_chat.call(:daniel_maya, :maya),
    in_chat.call(:ben_priya, :ben), in_chat.call(:ben_priya, :in_v2_already),
    in_chat.call(:daniel_chloe, :daniel), in_chat.call(:daniel_chloe, :chloe)
  ]

  said = lambda do |name, chat_name, person, at, content|
    { id: id("message-#{name}"), conversation_id: id("chat-#{chat_name}"), sender_id: id(person), content: content, created_at: at, updated_at: at }
  end
  add "messages", [
    said.call(:too_old, :daniel_lisa, :lisa, Time.utc(2025, 2, 27, 3), "See you at Bishan."),
    said.call(:move, :daniel_lisa, :lisa, Time.utc(2026, 11, 1, 2), "Hi coach, can we move to 5pm?"),
    said.call(:sure, :daniel_lisa, :daniel, Time.utc(2026, 11, 1, 2, 30), "  Sure, 5pm works.\n"),
    said.call(:photo, :daniel_lisa, :lisa, Time.utc(2026, 11, 2), nil),
    said.call(:blank, :daniel_lisa, :lisa, Time.utc(2026, 11, 3), "  \n"),
    # 4,499 characters: three messages in v2.
    said.call(:long, :daniel_lisa, :daniel, Time.utc(2026, 11, 4), ([ "drill" ] * 750).join(" ")),
    said.call(:stranger, :daniel_lisa, :tom, Time.utc(2026, 11, 5), "Wrong chat."),
    said.call(:second, :daniel_lisa_second, :lisa, Time.utc(2026, 12, 1, 5), "Is Saturday still on?"),
    said.call(:maya_tom, :maya_tom, :maya, Time.utc(2026, 10, 1, 1), "Welcome, Tom."),
    said.call(:ops, :ops_lisa, :staff, Time.utc(2026, 10, 1, 1), "Your refund is on its way."),
    said.call(:group, :group, :daniel, Time.utc(2026, 10, 1, 1), "Group lesson on Sunday."),
    said.call(:to_closed, :daniel_closed, :daniel, Time.utc(2025, 12, 1, 1), "See you next week."),
    said.call(:coaches, :daniel_maya, :maya, Time.utc(2026, 10, 1, 1), "Can you cover my Friday?"),
    said.call(:both_ways, :ben_priya, :ben, Time.utc(2026, 10, 1, 1), "Hello."),
    said.call(:only_photo, :daniel_chloe, :daniel, Time.utc(2026, 10, 1, 1), ""),
    # Its chat is gone from v1.
    said.call(:orphan, :gone, :lisa, Time.utc(2026, 10, 1, 1), "Hello?")
  ]

  saw = ->(message, person, at) { { message_id: id("message-#{message}"), user_id: id(person), seen_at: at }.merge(stamps) }
  add "message_reads", [
    saw.call(:move, :lisa, Time.utc(2026, 11, 1, 2)), saw.call(:move, :daniel, Time.utc(2026, 11, 1, 2, 20)),
    saw.call(:sure, :daniel, Time.utc(2026, 11, 1, 2, 30)), saw.call(:sure, :lisa, Time.utc(2026, 11, 1, 3)),
    saw.call(:long, :daniel, Time.utc(2026, 11, 4)), saw.call(:long, :lisa, nil),
    saw.call(:second, :lisa, Time.utc(2026, 12, 1, 5)),
    saw.call(:maya_tom, :maya, Time.utc(2026, 10, 1, 1))
  ]
end
