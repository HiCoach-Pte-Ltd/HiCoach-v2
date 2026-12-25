# HiCoach data retention policy (drafted 6 Dec 2026; approved by Joshua, 11 Dec 2026)

How long HiCoach keeps each kind of data, and what happens when that time ends. Written to keep the cost
per customer flat over time and to meet Singapore law. It is also the written retention policy that the
Data Protection Trustmark (DPTM) audit asks for. Joshua decided on 11 Dec 2026 that no accountant's or
lawyer's review is needed (spec, open decisions 12 and 14), and that older records leave the live database
for cheaper storage ("Where older records go").

## The rules this follows

- **Accounting records: at least 5 years.** Under the Companies Act (s 199), a company keeps its accounting
  records for at least 5 years from the end of the financial year the transactions were completed in. IRAS
  asks for 5 years from the relevant Year of Assessment, which ends later. HiCoach works to the later one,
  so money records are kept for **7 years** from the transaction. GST records also need 5 years.
- **Personal data: no longer than needed (PDPA s 25, the Retention Limitation Obligation).** Once data no
  longer serves its purpose or a legal or business need, HiCoach deletes it or anonymises it, so it can no
  longer be linked to a person. Archiving it, or limiting who can read it, still counts as keeping it.
- **DPTM (SS 714:2025)** asks for a written retention policy for each type of personal data, covering
  disposal, destruction or anonymisation, and covering third parties that hold the data (Airwallex, Google,
  the email provider, Sentry). This document is that policy. CSA's Cyber Essentials mark (the SME baseline)
  and its Cyber Trust mark cover security, not retention, but expect logs to be kept long enough to look
  into an incident (below: 1 year for the security log).
- **Card data:** HiCoach never stores card numbers. Airwallex holds them (PCI DSS is Airwallex's).

## Why cost stays flat

A lesson with everything attached to it (cancellation, earnings, notifications) is about 2–3 KB. A busy
coach adds about 3 MB a year, about US$0.0005 a month at Cloud SQL's SSD price (about US$0.17 per GB a
month). What grows without limit is housekeeping data, chat photos and videos, logs, and screens that read
a coach's whole history. The schedule below prunes the first three, and screens use totals instead of
reading history (Home's summary is to move to SQL totals before v1 data arrives; handover §5).

## The schedule

| Data | Kept for | Then | Why |
|---|---|---|---|
| Payments, refunds, HiCoach fees, earnings, wallet entries, withdrawals and payouts, promo code use, invoices | 7 years from the transaction: 2 years in the live database, then in the archive ("Where older records go") | Anonymised: the amounts stay for HiCoach's own totals, the link to the person is removed | Companies Act s 199, IRAS, GST (5 years from the later of the financial year and the Year of Assessment) |
| Lessons, series, cancellations, waivers, penalty points, credit and package records | 7 years from the lesson (or the package's last use): 2 years in the live database, then in the archive | Anonymised with the money records they explain | They are the supporting documents for the money records; penalty points stop counting after 14 days but the record stays with its lesson |
| Disagreements about a lesson: what each side wrote and HiCoach's decision | With the lesson: 7 years | Anonymised with it | They explain why a lesson was charged, or wasn't |
| Photos and PDFs sent with a disagreement | 2 years from when they were sent (Joshua, 11 Dec 2026); an upload never sent with one: 1 day | Deleted (`ClearDisagreementFilesJob`, daily) | Same as chat text: card disputes can be raised for up to about 18 months. Photos may show children, so they aren't kept for the lesson's 7 years |
| Monthly totals per coach (best month, insights) | As long as the coach's account exists | Deleted with the account | Small; replace reading history |
| Active accounts: profile, WhatsApp number, coach profile, weekly hours, students, settings | While the account is open | See "Closed accounts" | Needed to run the service |
| Chat messages (text) | 2 years from the message | Deleted daily (`ClearOldRecordsJob`, built 20 Dec 2026) | Covers disputes and contests; card disputes can be raised for up to about 18 months |
| Chat reports and blocks | 2 years after the account of either person in the chat closes (Joshua, 22 Dec 2026; it was 2 years from the chat's last message) | Deleted daily (`ClearOldRecordsJob`) | Not deleted at the closing itself: a person who was reported could then close their account to erase the report. While both accounts are open, a block stops the blocked person writing again, and a report is what staff judge a later one against. Neither holds the chat's messages, which still go after 2 years |
| Chat photos and videos | None. v2 chat stores none (spec, Chat, 8 Dec 2026), and v1's are not carried over (decision 20, 11 Dec 2026) | Nothing to delete | The largest growing cost, so none is kept |
| Coach profile picture and showcase video | While the account is open; a replaced file is deleted at once | Deleted | Only the current one is shown |
| Visits to a coach's booking page: when, and a made-up number for the browser, never who it was | 2 years from the visit | Deleted daily (`ClearOldRecordsJob`) | The coach's Stats: how often the page was opened, and by how many people |
| Notifications (in-app list, push and email records: `notifications`, `push_messages`) | 90 days | Deleted daily (`ClearOldRecordsJob`, with every push record, a chat message's too; built 20 Dec 2026) | Only recent ones are shown: the app's list of notices shows the last 90 days |
| When each thing waiting on an answer was last reminded, each lesson reminder went and each coach was last briefed (`reminders`) | 7 days after the reminder's time | Deleted (by the reminder run, every minute) | Only needed while the thing waits (anything waiting is reminded at least daily), until the lesson (its reminder goes at most about 4 days before), or for one evening |
| Sign-in tokens | Until 30 days after they were last used, a year after signing in at most, or until the person signs out | Deleted daily | Security; housekeeping |
| Emailed codes (password reset; the first Google or Apple sign-in of a moved account) | Until used or 15 minutes, then until the next daily run: at most about a day. Only a scrambled form of the code is kept, never the code. The row holds the address it was asked for, and one is kept the same way for an address with no account, so that a try can't show who has an account | Deleted daily (`EmailCodes.sweep`), with the address | Security |
| Busy times read from a person's Google or Apple Calendar: the start and end of each, never a title, a place or who it is with | Until a day after the busy time has ended, or at once when the calendar is disconnected. What stays is each coach's hours for the day as totals, with the lesson records; the totals go when the coach closes their account (Decided, Joshua, Q60) | Deleted nightly (`Coach::DayHours.sweep`); the totals at closing (`Coach::CloseAccount#settle`) | Only needed to keep bookings off a busy time |
| Google Calendar connection tokens | Until disconnected or the account closes | Deleted at once | Not needed after |
| Device tokens for push | Until the app reports them invalid or the account closes | Deleted | Not needed after |
| Finished background jobs | 7 days (failed ones 30 days) | Deleted | Housekeeping; enough to look into a failure |
| Payment and calendar provider messages (webhooks) | 90 days | Deleted | The payment records they create are kept under the money row |
| Application logs (Cloud Logging) | 30 days (the free default bucket) | Deleted by Google | Debugging |
| Security log: sign-ins, password changes, admin actions ("Also done by staff" on the panel's Staff page: `staff_actions`; joining a student's two accounts: `account_joins`, waits for Joshua's yes, P49. One that was finished stays as long as the closed account's own record, so that an old sign-in is told where the lessons are) | 1 year | Deleted daily (`ClearOldRecordsJob`) | Looking into incidents (Cyber Essentials / Cyber Trust expectation) |
| Error reports (Sentry) | 90 days | Deleted by Sentry | Debugging |
| App analytics (Firebase Analytics) | 2 months at user level (Firebase's shortest setting); aggregate reports are unaffected | Deleted by Google | Not needed per person |
| Database backups | 14 days (point-in-time recovery inside that) | Overwritten | Disaster recovery; a deleted record is gone from backups within 14 days |

## Where older records go (Decided, Joshua, 11 Dec 2026)

Joshua asked that records not sit in paid cloud storage for years, so recurring fees don't grow. The live
database (Cloud SQL) keeps the last 2 years of money, lesson, credit and package records: enough for every
screen, dispute and chargeback (card disputes can come up to about 18 months later).

- **After 2 years**, a monthly job exports those records to an encrypted file in a Google Cloud Storage
  bucket on the Archive storage class (about US$1.20 per terabyte a month, the cheapest Google offers),
  then removes them from the live database. Monthly totals stay in the database, so Home and insights
  still show past months.
- **At 7 years** from the transaction, a lifecycle rule deletes the archive file. Anonymised totals stay.
- **Reading the archive** is for staff only, for an audit or a tax question; every opening is written to
  the security log. Archive storage charges to read a file back and keeps each file at least a year,
  which suits files read rarely.
- **A copy on HiCoach's own computers** is allowed only as an extra backup, never the only copy: an
  encrypted drive, kept locked away, with the same 7-year end. PDPA's protection duty applies to it as
  much as to the cloud, and a lost drive is a breach to report.

For scale: a busy coach adds about 3 MB a year, so 1,000 coaches over 7 years is about 21 GB. Most of the
saving is in not keeping logs, media and backups long, which the schedule above already does.

## Closed accounts

When someone closes their account (a coach can't while a student still holds package credits with them):

1. **At once:** delete the profile picture, showcase video, chat photos and videos, device and calendar
   tokens, sign-in tokens, the password, the WhatsApp number (which stays while HiCoach still has money to give back to the person),
   the Google and Apple sign-in ids (not those of an empty account that staff joined to the person's other account: they stay
   until that one is closed too, so that an old sign-in is told where the lessons are; waits for Joshua's yes, P49), and a coach's totals of hours read from their own calendar
   (Decided, Joshua, Q60); remove the person from search and from other people's lists.
2. **Kept, then anonymised:** the name and email on money records and the lessons they explain stay until
   those records' 7 years end, because the law needs them. The people they had lessons or chats with still see the name there.
   Somebody who comes back with the same email, through Google or Apple, starts a new account with nothing in it, and the closed one stays as it is.
3. **Chat text**, and the **photos and PDFs sent with a disagreement**, follow their own 2-year rule.
4. **Chat reports and blocks** are deleted 2 years after the closing.

**Inactive accounts:** an account with no sign-in for 3 years, no money in its wallet and no unexpired
credits is sent an email; if there is still no sign-in 30 days later, it is closed as above. (Built 22 Dec
2026: `Identity::Inactive`; `docs/requirements.md`, "Accounts nobody signs in to".) An account HiCoach staff switched
off, or a coach they removed, is closed the same way once it has been off for 3 years, without an email.

## How it is carried out

- A daily job (Solid Queue) deletes and anonymises what has passed its time, in batches, and writes a line
  to the security log for each run (what kind, how many). DPTM expects proof that disposal happens. (Built
  23 Dec 2026: `Disposal`, one line a day for each kind, 0 when nothing was due, kept 1 year like the rest of
  that log. It counts notices, push records, chat text, chat and other reports, blocks, the sign-in log, ended
  sign-ins, emailed codes, files of a disagreement, the Invite list, busy times from calendars and visits to a coach's booking page. No page
  shows it: a developer reads it out for an audit. Making old records anonymous isn't built.)
- Cloud Storage lifecycle rules delete chat media after 1 year without any app code.
- Retention settings on Google Cloud (Cloud SQL backups, Cloud Logging), Firebase and Sentry are set as
  above and noted in the deploy checklist.
- Built with the Cloud Run deploy task, before launch and before the v1 import. The v1 import brings only
  what this schedule still allows (for example, no chat media older than 1 year).
- Review this policy once a year, and whenever a new kind of data is added.

## Sources

- [Companies Act s 199 retention (Raffles Corporate Services)](https://rafflescorporateservices.com/section-199-companies-act-singapore-records-retention-2026/)
- [IRAS: Business records that companies must keep](https://www.iras.gov.sg/irashome/Businesses/Companies/Learning-the-basics-of-Corporate-Income-Tax/Business-Records-That-Companies-Must-Keep/)
- [IRAS: GST record keeping](https://www.iras.gov.sg/taxes/goods-services-tax-(gst)/basics-of-gst/keeping-records)
- [PDPC Advisory Guidelines, Chapter 18: the Retention Limitation Obligation](https://www.pdpc.gov.sg/-/media/Files/PDPC/PDF-Files/Advisory-Guidelines/AG-on-Key-Concepts/Chapter-18-9-Oct-2019.pdf)
- [IMDA: Data Protection Trustmark certification](https://imda.gov.sg/how-we-can-help/data-protection-trustmark-certification) and its [checklist](https://imda.gov.sg/-/media/imda/files/programme/dptm/dptm-checklist-220321.pdf)
- [CSA: Cyber Trust mark](https://www.csa.gov.sg/our-programmes/support-for-enterprises/sg-cyber-safe-programme/certification-for-the-cyber-trust-mark/)
