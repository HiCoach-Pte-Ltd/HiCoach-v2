# The store pages, ready to paste (drafts, 23 Dec 2026)

Drafts for Joshua to read, change and paste. Nothing here has been sent to Apple or Google. The order to work in is
section O of `docs/deploy/joshua-steps.md`; it says which of these files each step needs.

| File | What it is for |
| --- | --- |
| `texts.md` | Name, subtitle, descriptions, keywords and what's new |
| `reviewer-notes.md` | The notes and sign-ins for both stores' reviewers |
| `privacy-forms.md` | Apple's App Privacy and Google's Data safety, question by question. For Joshua |
| `words-to-approve.md` | Two short texts for the terms and the policy. A proposal, not in use. For Joshua |
| `privacy-policy-proposal.md` | Words proposed for the privacy policy, each with its source. Not the policy |
| `age-forms.md` | The facts for both age ratings |
| `guidelines.md` | The app beside Apple's and Google's rules: what is fine, what could be refused, what wasn't checked |
| `pictures/` | The store pictures, in a folder for each size |

## The pictures

**From a browser, to be compared with a phone.** They are the real app, drawn by its web build at each phone's and tablet's
size. A phone also shows the time and battery at the top, and may space letters a little differently. Before sending them
in, open the same screens on your phone and look for anything that differs.

The people, places, prices and messages are made up, and each picture says "Sample people, places and prices".

| Folder | Size | Where it goes |
| --- | --- | --- |
| `iphone-6.3-inch` | 1206 × 2622 | Apple. Required |
| `iphone-6.9-inch` | 1320 × 2868 | Apple. Optional, for the larger iPhones |
| `ipad-13-inch` | 2064 × 2752 | Apple. Required, because the app runs on iPad |
| `android-phone` | 1080 × 1920 | Google, phone. Takes 8 at most |
| `android-tablet` | 1440 × 2560 | Google, 7-inch and 10-inch tablet. Takes 8 at most in each |
| `google-feature-graphic.png` | 1024 × 500 | Google, feature graphic. Required |
| `google-icon.png` | 512 × 512 | Google, app icon. The app's own icon, made smaller |

`student-1` to `student-6` come first, then `coach-1` to `coach-4`. For Google, leave out `student-4` and `coach-4`.
On the tablet pictures the student side is drawn as on a small tablet, so its words can be read.

Apple's sizes were read on its page
[Screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)
on 23 Dec 2026. Google's come from search results that quote its help page
[Add preview assets](https://support.google.com/googleplay/android-developer/answer/9866151), which can't be opened from
Claude's machine: not checked there.

To make them again after a screen changes: `mobile/tool/store_pictures.py` says how at its top.
