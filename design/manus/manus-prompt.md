Design a new student and parent side for HiCoach, a Singapore app for booking lessons with sports coaches. Build it as a clickable web prototype at phone size. The layout is modelled on ClassPass. The brand is HiCoach's own and is fixed.

I have attached:

- `hicoach-student-brand-sheet.md`: colours, fonts, shapes, components and wording rules. Follow it exactly.
- `hicoach-logo.svg`: the logo.
- Screenshots of ClassPass screens, if any are attached. Use them for layout only.

## What HiCoach is

- Students and parents find a coach, book lessons, buy packages of lesson hours and pay.
- Tennis is the only sport at launch. More sports come later.
- Most lessons are one coach with one student, at a court the two agree on. Most students keep one coach and have a lesson every week.
- There are also group classes, of 2 or more students with one coach. A group class starts in one of two ways:
  1. The coach sets up a class with a time, a place and a number of places. Students find it and join while there are places left.
  2. A student or parent who is booking a time with a coach asks to make it a group class. Once the coach accepts, they get a link to send their friends, and the friends join without asking the coach.
- In both kinds each student pays for themselves. Each coach sets their own hourly price for each student at each class size, for example S$80 alone, S$60 each with 2 and S$50 each with 3. HiCoach sets no group price. A student pays the coach's price for the number of students in the class when it starts.
- A coach offers group classes only up to the largest size they have set a price for. A coach who has set a price for one student only offers no group classes.
- Parents book for their children. Children have no login.
- A booking is a request. It is booked only when the coach accepts.
- Everything is in Singapore: S$ prices, Singapore time, Singapore towns.

## What to take from ClassPass

Take these four layout ideas:

1. Big photo cards. The photo fills the top of the card and the text sits below it. Rows of cards scroll sideways under a short title with "See all" at the right.
2. Search with filters and a map. A search bar stays at the top with filter chips under it. A switch changes the results between a list and a map.
3. A day strip with time slots. A row of dates scrolls sideways across the top of the coach's page. The free times for the picked day are listed under it.
4. Credit shown early. A student who has credit with a coach sees it near the top of the screen, before they scroll.

Do not use ClassPass's name, logo, colours, fonts, photos, icons or wording anywhere. Do not copy any ClassPass screen exactly.

## The person using it

Lisa Moh, a parent in Tampines. Her daughter Chloe is 9. Today is Sat 12 Dec 2026, 8:45 am.

Draw Lisa in two states:

- State A, new: she has no coach yet. Screens 1 to 8 and 12 to 14.
- State B, three months on: Chloe has a lesson with Daniel Reyes every Saturday at 11:00 am, and Lisa has 3 hours of tennis credit with Daniel until 1 Oct 2027. Screens 9 to 11.

## Screens to build

Each screen is its own page at 390 by 844 pixels. Link them so the whole path can be tapped through. Add an index page that lists every screen. Phone size only. Do not make a tablet or computer layout.

Every full screen has one dark band at the top, filled with Ink (#0B1311), and no other dark area. The band holds the most important thing on that screen, not only a title:

- Home, screens 1 and 9: the greeting, and on screen 1 the search bar and the "Your area" picker.
- Find a coach, screens 2 and 3: the title, the search bar and the filter chips.
- Coach page, screens 5, 6 and 10: the large photo comes first, and the band sits directly under it with Daniel's name, the heart, the badge, the rating and the hourly rate.
- Booking details and request sent, screens 7 and 8: the day and time, and the line about the lesson.
- Lessons, screen 11: the title and the "Coming up" and "History" switch.
- Group class page, screens 12 and 14: the class's name on screen 12 and "Your place is booked" on screen 14, with the coach's photo and name under it.
- Booking details as a group class, screen 13: the same as screen 7.

On the band, main text is Paper, secondary text is Grey on dark (#A9B6AF) and accents are Emerald 400. Below the band the page is Paper 2 with Paper cards. Sheets that slide up, such as the filters, have no band.

State A:

1. Home for someone with no coach. A browse page. From the top: a greeting, the search bar, a "Your area" picker set to Tampines, and sport chips with "Any sport" first. Then rows of coach cards that scroll sideways: "Near Tampines", "Verified coaches", "Good with kids", "Group classes". One banner sits between two rows as a plain labelled box that reads "Promotion banner". HiCoach supplies its picture and words later, so write no offer in it. A group class card shows the time, the class name, "With Daniel Reyes", the place, the places left and the price for each student. Tapping it opens screen 12. A line near the foot reads "Have a coach already? Open their link."
2. Find a coach, list view. The search bar, filter chips, a "Coaches" and "Group classes" switch, a count of coaches, a list and map switch, then full-width coach cards. With "Group classes" picked the list shows group class cards, soonest first. "Show more coaches" after 20 cards.
3. Find a coach, map view. A map of Singapore with one bubble for each town, showing how many coaches are near it. Tapping a bubble opens a sheet with those coaches' cards. Never put a pin on a coach's own address.
4. Filters sheet. Sport, then area as a list of Singapore towns with "Anywhere in Singapore" first, then tags. The tags are Balls Provided, Kid-Friendly, Group Lessons, Court Provided and Court Booking Required. Tags show only after a sport is picked.
5. Coach page for Daniel Reyes. A large photo at the top. In the dark band under it: his name with a heart button at its right, the "Verified Coach" badge, "4.8 (12 reviews)" and "Tennis, S$80 an hour". Below the band: "About 4 km from Tampines" and his tags. A "Watch Daniel's video" button. A lesson length picker: 30 min, 1 h, 1 h 30 min, 2 h, with 1 h picked. The day strip, which starts today and runs 4 weeks. Under it the picked day's start times grouped as Morning, Afternoon and Evening. Each time shows its price. Times that are taken are crossed out. A "Custom time" link. Then the 5 newest reviews and "Show all reviews". A bar fixed to the foot holds "Buy a package" as the secondary button and "Next" as the primary button.
6. Coach page with a time picked. Wed 16 Dec is picked in the day strip and 7:30 pm is picked in the times. The foot bar reads "Wed 16 Dec, 7:30 pm, 1 h, S$80" with "Next".
7. Booking details. "Wed 16 Dec, 7:30 pm" and "1 h of tennis with Daniel, S$80". "Who is it for?" with Me, Chloe and "A new child". "How many students?" with "Just one student" picked and "A group class of up to 2", "up to 3" and "up to 4" as the other choices. These choices are the class sizes Daniel has set a price for. A coach with a price for one student only shows no "How many students?" question. A "Repeat every week" switch. Rows for Place ("Agree with Daniel"), Court booking ("Not sure yet") and Note ("Add"). The card row reads "Visa ending 4242". Do not design a form for typing card numbers, because the payment company supplies that screen. The money line reads "S$80 is held on your card, not taken. Free to cancel until 24 hours before." The primary button reads "Ask Daniel".
8. Request sent. "Your lesson is booked once Daniel accepts." The lesson's details, a "Message Daniel" button and "Take back request".

State B:

9. Home for someone with a coach. This screen is about Lisa's own lessons, not browsing. From the top: the next lesson ("Tennis with Daniel", "Chloe", "Sat 12 Dec, 11:00 am", "Condo court, East Coast"), then "Waiting for you" with one amber card ("Move to Mon 14 Dec, 5:00 pm?" with Accept and Decline), then "Your coach". The coach card shows Daniel's photo, "3 h of credit until 1 Oct 2027" in large type, and Book and Message buttons. "Find a coach" is a small link at the foot, not a row of cards.
10. Coach page for Daniel in State B. The same page as screen 5, with a credit strip directly under his name: "You have 3 h of credit with Daniel". Times show "1 h of credit" in place of a price.
11. Lessons. Two parts, "Coming up" and "History". Coming up lists lessons by date with a time block at the left of each row. History is grouped by month, with what each lesson cost at the right: "1 h of credit", "S$80" or "Cancelled".

Group classes, in State A:

12. Group class page, for a class the coach set up. The band reads "Beginners' clinic" with Daniel's photo and name. Below it: the description, then rows with icons for "Sat 19 Dec, 4:00 to 5:00 pm", "Kallang Tennis Centre" and "2 of 4 places left". A note titled "What each student pays" reads "An hour of Tennis: S$80 alone, S$60 each with 2, S$50 each with 3, S$45 each with 4." These are Daniel's own prices, so write them as his, never as HiCoach's. A note titled "Before you join" reads "For players who can already rally." Then one box for joining: a "Me, Lisa" switch, a row for Chloe, the card line "Visa ending 4242", the money line and a "Join" button. The money line reads "Nothing is taken now. We hold S$80 on your card for each student 6 days before the class. When the class ends you pay the price above for the number of students in it, and the rest goes back to your card."
13. Booking details as a group class, for a class the student starts. The same screen as 7, with "A group class of up to 4" picked under "How many students?". Picking it shows three more things. First, the line "An hour of Tennis: S$80 alone, S$60 each with 2, S$50 each with 3, S$45 each with 4." Second, the line "Once Daniel accepts, you get a link to send your friends, and they join without asking Daniel. Each of you pays for yourself, by how many are in the class when it starts. A class needs a place." Third, a choice between "Every week" and "Just once", which takes the place of the "Repeat every week" switch. The Place row is filled in with "Kallang Tennis Centre", because a class needs a place. The primary button reads "Ask Daniel".
14. Group class page after Daniel accepts. The band reads "Your place is booked" with the "Booked" chip. Below it: "Wed 16 Dec, 7:30 to 8:30 pm", "Kallang Tennis Centre", and a box that reads "3 places are left. Send your friends the link and they can join the class themselves." with a "Share the link" button. Under it a list of who has joined, with Lisa first.

The four tabs at the foot of every main screen are Home, Lessons, Messages and Account. Messages and Account can be plain placeholder pages.

## Sample coaches

Use Daniel Reyes as given. Add five more sample tennis coaches with ordinary Singapore names, hourly rates between S$60 and S$120, and different towns. Give two of them the "Verified Coach" badge, two of them "ID checked" and one no badge. Give one of them "No reviews yet". Give three of them their own prices by class size, each different from Daniel's and from each other, and give the other two a price for one student only. "Verified Coach" has the green seal from the brand sheet. "ID checked" is a plain Grey label with a small tick and no green seal.

Daniel's free hours: Mon 7 to 10 am and 5 to 9 pm. Tue 5 to 9 pm. Wed 7 to 10 am and 5 to 9 pm. Thu 5 to 9 pm. Fri off. Sat 7 am to 12 pm and 4 to 7 pm. Sun 7 to 11 am. On Wed 16 Dec, 8 to 9 am and 6 to 7 pm are taken. Start times are on the hour and the half hour.

For photos, use the photos I attached. Where there is none, show the person's initial on a pale green circle or block. Do not use stock photos of smiling models.

## Rules the design must keep

Brand:

- Use only the colours, fonts, corner sizes and icons in the brand sheet. Define them once as CSS variables.
- Primary buttons are dark Ink text on Emerald 500. Never white text on green.
- Green marks the one thing that is next or picked. Do not use it as decoration.
- One dark Ink band at the top of each full screen, as described under "Screens to build". No second dark area.
- The badge for a fully checked coach reads "Verified Coach", with a capital C. Never "Verified" alone.
- No gradients, glows, neon or capital-letter labels with wide spacing.
- Buttons, titles and labels are sentence case. No exclamation marks. No emoji.

Words:

- A booked hour is a "lesson". Never "session". "Class" is only for a group class. Write "group class", never "group lesson", except the tag "Group Lessons".
- Prices read "S$80". Rates read "Tennis, S$80 an hour". Never "From S$80".
- Dates read "Wed 16 Dec, 7:30 pm".
- Ratings read "4.8 (12 reviews)" or "No reviews yet". A reviewer shows as "Lisa M.".

Product:

- Credit is hours with one coach for one sport. Never show one wallet or one balance across coaches.
- Credit pays for lessons only. A group class is always paid by card.
- Do not invent features. No memberships, subscriptions, points, streaks, levels, referral rewards, "first lesson free" or discounts that are not written here.
- Do not sort or label coaches by rating. No "Top rated" row.
- Do not show a coach's address, phone number or written biography.
- The card is held, not charged, when a lesson is booked. Keep the money sentences exactly as written above.
- The coach's video never plays by itself.

Access:

- Text contrast of at least 4.5 to 1. Tappable things are at least 44 pixels tall.
- Never show a state by colour alone. Add a word, a tick or an icon.
- Text must be able to grow. Do not fix the height of boxes that hold text.

## How it should look and feel

It should look calm and well made, and a parent should be able to book a lesson without thinking.

Easy to use:

- One main action on each screen. It is the only Emerald 500 button, and it sits at the foot of the screen where a thumb reaches it.
- Show only what the next tap needs. Put optional things behind a row that opens, not on the screen.
- Booking a lesson from the coach page takes three taps after the time is picked: Next, Ask Daniel, done. Do not add steps.
- Keep the picked day, time and price in view at the foot of the screen while the person scrolls.
- Every screen says where the person is and has a way back.
- Use the same card, the same chip and the same button everywhere. A thing that looks the same works the same.
- At most one short line of explanation on a screen, and only about money or cancelling.
- Draw the empty and loading states of screens 1, 2 and 11. An empty screen offers one useful action.

Good to look at:

- Photos carry the screen. Keep text off the photos and keep everything else quiet.
- Give things room. Use 20 pixel screen margins, 16 pixels inside cards and 24 to 32 pixels between sections.
- Make the order of importance plain by size. Names, prices and times are large and in Sora. Details are smaller and Grey.
- Line things up on one left edge. Do not centre blocks of text.
- Separate things with space and the page colour. Use lines only at card edges and between list rows.
- Do not put a card inside a card. Do not give every row an icon in a coloured circle.
- No decoration that carries no meaning: no patterns, no blobs, no illustrations of sports gear.
- Motion is small and quick, about 0.2 seconds, and only where something changes. Nothing moves by itself.

## What to deliver

- A working web prototype in plain HTML and CSS, with a little JavaScript for the day strip, the list and map switch, the sheets and picking a time. No sign-in and no server.
- Load Sora, Plus Jakarta Sans and Material Symbols Rounded from Google Fonts.
- A published link I can open on my phone, and the files as a zip.
- One screenshot of each screen.
- A short list at the end of every place where you could not follow a rule, and every choice you made that this brief does not cover.

Before you build all fourteen screens, show me screen 1 and screen 5 and wait for my answer.
