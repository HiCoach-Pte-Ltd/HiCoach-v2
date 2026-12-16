# Story tests

A story test follows one thing real people do, from start to end, across every side of HiCoach it
touches: the hicoach.app student pages, the app's API (student and coach), the admin panel, the
server's services and jobs, what each person is told (their notices, pushes and emails) and the money
(Airwallex stood in for by `Payments::Fake`). It uses the sample people: Daniel Reyes (coach), Lisa
Moh (parent), Chloe (her daughter) and Tom (Chloe's second parent).

Each story is one file, `<story>_story_test.rb`, with the story in plain words at the top and each
step as a named section. It checks what people see: words on a page, fields the app shows, the
notices in their list. A step a person can't do the way they would (a missing button, a wrong word,
an error) is marked `# DEAD END:` in the test and listed under "To fix" in `docs/roadmap.md`.

`story_helper.rb` has what the stories share. `bin/rails test` and `bin/ci` run this folder with the
rest of the suite; one story on its own: `bin/rails test test/stories/booking_from_the_page_story_test.rb`.

## The eight stories

| # | Story | State |
| --- | --- | --- |
| 1 | Daniel sends Lisa a lesson link, Lisa confirms and saves a card, the lesson ends, Lisa is charged, the money shows in Daniel's wallet and in the admin panel | Written: `lesson_link_to_payment_story_test.rb` |
| 2 | Lisa books from Daniel's page, Daniel accepts, and both get told | Written: `booking_from_the_page_story_test.rb` |
| 3 | Lisa cancels late and Daniel is paid; Daniel reschedules and Lisa answers; rain cancels a lesson | Not written |
| 4 | Lisa buys a package and uses its credit; Daniel sees the credit run down | Written: `package_credit_story_test.rb` |
| 5 | Daniel and Lisa chat, and a lesson made from the chat appears for both | Written: `lesson_from_the_chat_story_test.rb` |
| 6 | Lisa disagrees about a lesson, staff decide in the admin panel, and both see the outcome and the money move | Not written |
| 7 | Chloe joins a group class, with the waiting list | Not written |
| 8 | Daniel withdraws, and staff see the payout | Not written |
