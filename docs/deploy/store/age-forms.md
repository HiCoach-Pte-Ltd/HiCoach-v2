# The facts for both age ratings (draft, 23 Dec 2026)

App Store Connect → HiCoach → **App Information → Age Rating → Edit**. Play Console → **Policy → App content → Content
ratings**, and **Target audience and content**. Answer from this table. Neither form's own questions could be opened from here.

| Asked about | In HiCoach |
| --- | --- |
| Chat between people | Yes: a student or parent with a coach, one to one, text only. HiCoach staff can read it |
| Things people write that others see | Yes: coaches' profiles, photos and videos, the title and description of a group class, and reviews of coaches |
| Reporting and blocking | Yes. A chat can be reported and the other person blocked, by a coach or a student. A coach, a student or a parent can report a review. A student or a parent can report a coach's profile |
| A filter that stops bad words | Built. It works once your list is on the live server (`docs/deploy/live.md`, `live-blocked-words`). Until then: none. It reads a group class's title and description, and booking notes, as well (#1063) |
| Sharing where you are | No live location. A lesson's place is shown to the coach and the student |
| Ads | None from other companies. HiCoach's own banner can show at the top of Find a coach |
| Open web browsing | No |
| Buying things | Yes: sports lessons in person, by card. No digital goods |
| Gambling, contests, loot boxes, violence, sex, drugs, medical advice | None made by HiCoach |
| Parental controls, checking a person's age | None. A parent books and pays for a child, and gives the child's year of birth |

**Apple's words for some of the questions** ([its page](https://developer.apple.com/help/app-store-connect/reference/age-ratings-values-and-definitions/), read 24 Dec 2026):
User-Generated Content: yes. Messaging and Chat: yes. Social Media: no, there is no feed that spreads what people write. Shared Location: no.
Advertising: no, the banner is HiCoach's own and nobody pays for it. Parental Controls and Age Assurance: no. None of these raises the rating
by itself. **Don't choose 18+ yourself:** Apple then blocks the app in Singapore for anyone it hasn't confirmed is an adult.

**Which ages is the app for?** (Google: Target audience. Check on the page.) **18 and over** only. You decided on 23 Dec 2026 that 18 is the
youngest age for having your own sign-in; a child takes lessons through a parent's account. The app asks for the 18-or-over tick at
sign-up (#959). The terms don't say it yet.

On 1 Jan 2027 the form still had the old app's answer: 6-8, 9-12, 13-15, 16-17, and 18 and over. Google refused an update on 19 Dec 2026 because of it and the
advertising ID. When to change it: `docs/deploy/joshua-steps.md`, O, step 6. The form has fixed groups, so "14 and over" can't be chosen.

**Could the store page appeal to children?** (Google asks this too: check on the page.) No: the pictures and words speak to adults. Apple
doesn't allow words like "For Kids" outside its Kids Category (2.3.8), and none are used.
