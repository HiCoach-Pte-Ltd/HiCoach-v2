# HiCoach data retention policy (draft for Joshua, 6 Dec 2026)

How long HiCoach keeps each kind of data, and what happens when that time ends. Written to keep the cost
per customer flat over time and to meet Singapore law. It is also the written retention policy that the
Data Protection Trustmark (DPTM) audit asks for. **This is not legal advice: have HiCoach's accountant or
lawyer confirm the two legal periods (money records and closed accounts) before launch.**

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
| Payments, refunds, HiCoach fees, earnings, wallet entries, withdrawals and payouts, promo code use, invoices | 7 years from the transaction | Anonymised: the amounts stay for HiCoach's own totals, the link to the person is removed | Companies Act s 199, IRAS, GST (5 years from the later of the financial year and the Year of Assessment) |
| Lessons, series, cancellations, waivers, penalty points, credit and package records | 7 years from the lesson (or the package's last use) | Anonymised with the money records they explain | They are the supporting documents for the money records; penalty points stop counting after 14 days but the record stays with its lesson |
| Disagreements about a lesson: what each side wrote and HiCoach's decision | With the lesson: 7 years | Anonymised with it | They explain why a lesson was charged, or wasn't |
| Photos and PDFs sent with a disagreement | 2 years from when they were sent (Joshua, 11 Dec 2026); an upload never sent with one: 1 day | Deleted (`ClearDisagreementFilesJob`, daily) | Same as chat text: card disputes can be raised for up to about 18 months. Photos may show children, so they aren't kept for the lesson's 7 years |
| Monthly totals per coach (best month, insights) | As long as the coach's account exists | Deleted with the account | Small; replace reading history |
| Active accounts: profile, WhatsApp number, coach profile, weekly hours, students, settings | While the account is open | See "Closed accounts" | Needed to run the service |
| Chat messages (text) | 2 years from the message | Deleted | Covers disputes and contests; card disputes can be raised for up to about 18 months |
| Chat reports and blocks | With the chat's messages: 2 years from the chat's last message | Deleted | A report is part of a dispute's evidence; a block has no use once the chat is gone |
| Chat photos and videos | v2 chat stores none (spec, Chat, 8 Dec 2026). Any carried over from v1 (open decision 20): 1 year from the message | Deleted (Cloud Storage lifecycle rule) | The largest growing cost; rarely needed after a year |
| Coach profile picture and showcase video | While the account is open; a replaced file is deleted at once | Deleted | Only the current one is shown |
| Notifications (in-app list, push and email records) | 90 days | Deleted | Only recent ones are shown |
| Sign-in tokens | Until they expire or the person signs out | Deleted daily | Security; housekeeping |
| Password reset codes | Until used or 15 minutes | Deleted daily | Security |
| Google Calendar connection tokens | Until disconnected or the account closes | Deleted at once | Not needed after |
| Device tokens for push | Until the app reports them invalid or the account closes | Deleted | Not needed after |
| Finished background jobs | 7 days (failed ones 30 days) | Deleted | Housekeeping; enough to look into a failure |
| Payment and calendar provider messages (webhooks) | 90 days | Deleted | The payment records they create are kept under the money row |
| Application logs (Cloud Logging) | 30 days (the free default bucket) | Deleted by Google | Debugging |
| Security log: sign-ins, password changes, admin actions | 1 year | Deleted | Looking into incidents (Cyber Essentials / Cyber Trust expectation) |
| Error reports (Sentry) | 90 days | Deleted by Sentry | Debugging |
| App analytics (Firebase Analytics) | 2 months at user level (Firebase's shortest setting); aggregate reports are unaffected | Deleted by Google | Not needed per person |
| Database backups | 14 days (point-in-time recovery inside that) | Overwritten | Disaster recovery; a deleted record is gone from backups within 14 days |

## Closed accounts

When someone closes their account (a coach can't while a student still holds package credits with them):

1. **At once:** delete the profile picture, showcase video, chat photos and videos, device and calendar
   tokens, sign-in tokens and the password; remove the person from search and from other people's lists.
2. **Kept, then anonymised:** the name and email on money records and the lessons they explain stay until
   those records' 7 years end, because the law needs them. They are not used for anything else.
3. **Chat text**, and the **photos and PDFs sent with a disagreement**, follow their own 2-year rule.

**Inactive accounts:** an account with no sign-in for 3 years, no money in its wallet and no unexpired
credits is sent an email; if there is still no sign-in 30 days later, it is closed as above.

## How it is carried out

- A daily job (Solid Queue) deletes and anonymises what has passed its time, in batches, and writes a line
  to the security log for each run (what kind, how many). DPTM expects proof that disposal happens.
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
