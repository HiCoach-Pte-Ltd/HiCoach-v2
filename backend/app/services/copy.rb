# The one place the backend's wording is formatted: money, credits, durations, Singapore dates and
# times, and the Google Calendar line. Outcome sentences are built from these by the *Lines classes.
module Copy
  WEEKDAY_NAMES = %w[Monday Tuesday Wednesday Thursday Friday Saturday Sunday].freeze
  # Stands in a refusal's sentence for the lowest hourly rate, which follows HiCoach's fee (refusal).
  LOWEST_RATE = "{lowest rate}".freeze

  # Begins every line that stops someone who owes (UnpaidCharge) from booking, joining or buying. It names no lesson:
  # what is owed can be a lesson cancelled late, a class place or credit used from a package.
  OWES = "You still have something to pay.".freeze

  # The sentence shown with each refusal code (Requests::Refused), shared by the journey services.
  REFUSALS = {
    "invalid_date" => "That date isn't one of the weekly lesson's weeks.",
    "invalid_reason" => "That isn't a reason a lesson can be cancelled for.",
    # invalid_reason, for a link accepted since the coach asked to take it back
    "link_accepted" => "This lesson was accepted, so it's booked now and nothing is cancelled. To cancel it, choose Cancel again and say why.",
    # invalid_reason, for Weather
    "weather_all_later" => "Weather cancels one lesson, not all future lessons. Pick another reason, or cancel this lesson only.",
    "weather_too_early" => "A lesson can be cancelled for weather from 2 hours before it starts.",
    "reason_needed" => "Type the reason, so your student and HiCoach know why.",
    # reason_needed, for a reason that is too long
    "reason_too_long" => "Keep the reason to 300 characters.",
    "not_waiting" => "That request isn't waiting for an answer any more.",
    "on_holiday" => "You're on holiday at that time.",
    "time_taken" => "You already have a lesson at that time.",
    "too_late" => "The time to answer that request has passed.",
    "not_skippable" => "That week can't be skipped: it has started, it's already skipped, its lesson is cancelled, or the weekly lesson isn't running.",
    "not_found" => "That lesson isn't in your schedule.",
    "group_class_not_found" => "That class isn't in your schedule.",
    "class_place_gone" => "You don't have a place in this class any more.",
    "request_not_found" => "That request isn't yours to answer.",
    "series_not_found" => "That weekly lesson isn't in your schedule.",
    "not_reschedulable" => "That lesson can't be rescheduled: it has started, or it isn't confirmed.",
    "reschedule_waiting" => "A reschedule is already waiting for an answer on this lesson.",
    "slot_not_offered" => "That time isn't free any more. Pick another time.",
    # slot_not_offered, for a student's request with no time picked
    "pick_a_time_first" => "Pick a time first.",
    "one_time_for_series" => "A change to a weekly lesson offers one new time. To offer several, move this lesson only.",
    # Answering a request that offers several times
    "pick_a_time" => "Pick one of the times offered.",
    "time_not_free" => "That time is no longer free. Pick another of the times offered.",
    "week_not_open" => "Another time can't be picked for that week any more.",
    "invalid_scope" => "That isn't one of the ways to reschedule this lesson.",
    # invalid_date, for the reschedule picker's date
    "picker_date" => "Pick a date the picker shows.",
    "not_cancellable" => "That lesson can't be cancelled: it has started, or it isn't booked.",
    # not_cancellable, not_reschedulable and not_editable, once the lesson is cancelled (lesson_refusal)
    "already_cancelled" => "This lesson is already cancelled.",
    # cancel_cost_changed too, when "this and all future lessons" would cancel other lessons than the page listed
    "cancel_lessons_changed" => "The lessons this cancels have changed, so nothing is cancelled yet. Check them and press again.",
    "cancel_cost_changed" => "What cancelling costs has changed, so nothing is cancelled yet. Check it and press again.",
    # shown_changed (Shown), for the coach's cancel sheets and "Skip weeks"
    "cancel_changed" => "What happens when you cancel has changed, so nothing is cancelled yet. Check it and press again.",
    "skip_changed" => "Something about these weeks has changed, so nothing is skipped yet. Check them and press again.",
    # invalid_scope, for the cancel sheet
    "cancel_scope" => "That isn't one of the ways to cancel this lesson.",
    "not_reportable" => "Weather can't be reported for that lesson: it isn't booked, it hasn't started, it has ended, or weather is already reported.",
    # not_reportable, for a coach whose student's own report came in first
    "answer_weather_first" => "Your student has already reported the weather. Answer that report instead.",
    "answer_no_show_first" => "Your student reported that you didn't show up. Answer that report first.",
    "invalid_time" => "Weather can't be reported at that time. Pick one of the times shown.",
    # not_reportable, for a student's report (Weather::StudentReport)
    "student_not_reportable" => "Weather can be reported once for a lesson, from 1.5 hours before it starts until it ends.",
    "student_class_not_reportable" => "Weather can be reported once for a class, from 1.5 hours before it starts until it ends.",
    # not_waiting, for the coach's answer to a student's weather report
    "weather_answered" => "That weather report has already been answered.",
    # not_reportable and not_waiting, for a report that the coach didn't show up (NoShows)
    "no_show_not_reportable" => "You can report once that your coach didn't show up, from 10 minutes into the lesson until it ends.",
    "class_no_show_not_reportable" => "You can report once for each place that your coach didn't show up, from 10 minutes into the class until it ends.",
    # not_waiting, for the coach's choice about a lesson whose hold was lost (Payments::AnswerLostHold)
    "lost_hold_answered" => "There's nothing to choose for this lesson any more: it's cancelled, you've answered, the payment is held again, or it has started.",
    # not_waiting, for the coach's choice about a student who cancelled a class late (GroupClasses::AnswerLateCancel)
    "late_cancel_answered" => "There's nothing to choose for this student any more: you've chosen, the class has started, or both choices now cost the same.",
    # shown_changed, for the same choice
    "late_cancel_changed" => "What the other students pay has changed, so nothing is saved yet. Check it and choose again.",
    # not_reportable, for weather stopping a group class (GroupClasses::WeatherStop)
    "class_not_reportable" => "Weather can be reported once for a class, while it is on and a student is in it.",
    "no_show_answered" => "That report has already been answered, or it was taken back.",
    # The coach's record that the student didn't show up (StudentNoShows)
    "cant_record_no_show" => "You can record this from the lesson's start until 48 hours after it ends, unless the lesson was cancelled, " \
                             "weather was reported, or a report that you didn't show up is open or accepted.",
    "cant_undo_no_show" => "This can't be undone any more: the 48 hours after the lesson are over.",
    # Disagreeing about a lesson, and answering the other side (Disagreements::Write)
    "cant_disagree" => "That can't be sent now: it was sent already, or the 48 hours after the lesson are over.",
    "class_cant_disagree" => "That can't be sent now: it was sent already, or the 48 hours after the class are over.",
    "disagree_text" => "Say what happened, in up to 1,000 characters.",
    # The photos and PDFs added to it (Disagreements::Files)
    "cant_add_files" => "Files can't be added to this lesson now.",
    "class_cant_add_files" => "Files can't be added to this class now.",
    "file_type" => "Pick a JPG or PNG photo, or a PDF.",
    "file_size" => "A file can be up to 10 MB.",
    "file_count" => "You can add up to 5 files.",
    # The pictures of a coach's ID (Coach::IdPictures)
    "id_sides" => "Send one picture of the front and one of the back.",
    "id_tries" => "You've tried 10 times, the most in a day. Try again tomorrow.",
    "id_waiting" => "HiCoach has your pictures already, and is checking them.",
    "id_checked" => "HiCoach has already checked your ID.",
    "file_tries" => "You've tried 10 times, the most in a day. Try again tomorrow, or email the file to hello@hicoach.app.", # sent as file_count
    "not_waivable" => "There's nothing to waive on that lesson: it wasn't charged, nothing is left to give back, or it ended more than 2 weeks ago.",
    "invalid_amount" => "Pick one of the amounts shown. The credit given back can't be more than the lesson.",
    # invalid_date, for a holiday's dates
    "holiday_date" => "Pick a first and last day that are today or later, with the last day not before the first.",
    "holiday_too_long" => "A holiday can last up to 1 year. Pick an earlier last day.",
    "holiday_overlaps" => "You already have a holiday in those dates.",
    # shown_changed: what the holiday, or removing it or changing its dates, would do is not what the review said.
    "holiday_does_other" => "What happens to your lessons has changed, so nothing is done yet. Check it and press again.",
    # A student's holiday sent again with the same dates, and the switch for the late charges the other way.
    "holiday_not_waived" => "The holiday has these dates already, and the late charges weren't waived. You can waive a late lesson on its own page.",
    "holiday_waived" => "The holiday has these dates already, and the late charges are waived.",
    "holiday_nobody" => "Tick who is away.",
    "holiday_not_found" => "That holiday isn't in your schedule.",
    "student_not_found" => "That student hasn't booked with you.",
    "holiday_over" => "That holiday is over, so there is nothing to change.",
    "holiday_started" => "This holiday has started, so its first day stays. To start it on another day, remove it and set a new one.",
    # Sending a lesson link
    "link_time" => "Pick a start time on the hour or half hour that hasn't passed.",
    "link_length" => "Pick a length from 30 minutes to 3 hours.",
    "link_sport" => "Pick one of the sports you teach.",
    "link_rate" => "Set a rate from #{LOWEST_RATE} to S$1,000 an hour.",
    "link_student" => "Pick one of your students, or New student.",
    "link_place" => "Type the place, or leave it to the student.",
    "link_court" => "Choose who books the court.",
    # Booking a lesson as confirmed (Lessons::BookConfirmed)
    "confirm_student" => "Only one of your students can be booked as confirmed. Send a new student a lesson link.",
    "confirm_place" => "Enter the place to book this lesson as confirmed, or send it as a lesson link.",
    "confirm_distance" => "A lesson with a distance charge can't be booked as confirmed, because the distance charge is paid by card. " \
                          "Send it as a lesson link.",
    "confirm_notice" => "A lesson can be booked as confirmed only if it starts at least 24 hours from now. Send a sooner lesson as a lesson link.",
    # Creating a group class
    "class_capacity" => "Set how many students the class takes, from 2 to 30.",
    "class_minimum" => "Set the fewest students the class needs, from 1 to the number it takes.",
    "class_rates" => "Set a rate per student from #{LOWEST_RATE} to S$1,000 an hour for every class size, from the fewest students " \
                     "the class needs to the most it takes.",
    "usual_class_rates" => "Set a rate per student from #{LOWEST_RATE} to S$1,000 an hour for every class size, from 2 students " \
                           "to the most you take.",
    "class_place" => "Type where the class is.",
    "class_ends_on" => "Pick an end date on or after the first class, or leave it empty to run every week until you stop it.",
    "class_text" => "Keep the title to 60 characters, the place to 120, the description to 600 and the prerequisite to 300.",
    # Joining a group class on its link page
    "class_closed" => "This class can't be joined any more.",
    "class_gone" => "This class is no longer available.",
    "class_own" => "This is your own class. Students join here.",
    "class_hide_student" => "Pick from your own students.",
    "class_hide_place" => "Someone you picked has a place in this class, or their family does, so it can't be hidden from them.",
    "class_started" => "This class has started or been cancelled, so it can't be changed now.",
    "class_over" => "This class is over or was cancelled, so it can't be changed now.",
    "class_change_too_late" => "The class ends before then, so no class would have the new price or place.",
    "class_no_place" => "You don't have a place in this class.",
    # A press on a weekly class's page that doesn't say which week it was about.
    "class_page_old" => "This page was out of date, so nothing is changed. Check the day of the class and press again.",
    "class_scope" => "Choose just this class, or every week.",
    # invalid_reason, for a group class the coach cancels
    "class_reason" => "That isn't a reason a class can be cancelled for.",
    # invalid_reason, for a class somebody joined since the coach asked to cancel it empty
    "class_joined" => "Somebody has joined by now, so nothing is cancelled. To cancel, choose Cancel class again and say why.",
    "class_weather_all_later" => "Weather cancels one class, not every week. Pick another reason, or cancel this class only.",
    "class_weather_too_early" => "A class can be cancelled for weather from 2 hours before it starts.",
    "class_full" => "There aren't enough places left for everyone you added.",
    "class_full_one" => "There's no place left in this class.",
    "class_full_weekly" => "There aren't enough places every week for everyone you added.",
    "class_list_closed" => "The waiting list has closed: it can be joined until 3 hours before the class.",
    "class_way" => "Choose \"Join automatically\" or \"Tell me when there's a place\".",
    "class_in_line" => "Everyone you added is in the class or on its waiting list already.",
    # shown_changed (Shown), for joining a class, its waiting list, and changing to "Join automatically"
    "new_time_card" => "The new time is now too soon to put your card right afterwards, so nothing is moved yet. Put your card right first.",
    "new_time_late" => "The new time can no longer be cancelled free, so nothing is moved yet. Check it and press again.",
    "class_changed" => "Something about this class has changed, so no place is booked yet. Check it and press again.",
    "class_wait_changed" => "Something about this class has changed, so nobody is added to the waiting list yet. Check it and press again.",
    "class_way_changed" => "Something about this class has changed, so your choice for the waiting list isn't changed yet. Check it and press again.",
    "class_not_in_line" => "That place in line isn't there any more.",
    "class_who" => "Choose who is joining, or type a child's name.",
    "class_name" => "Keep each name to 80 characters.",
    "class_card_needed" => "Add a card before you join.",
    "class_wait_card_needed" => "Add a card to join automatically, or pick \"Tell me when there's a place\".",
    "class_card_declined" => "Your card was declined, so nobody has joined. Change your card, then join again.",
    "class_not_monthly" => "This class is paid for each time, not monthly.",
    "class_payment_owed" => "#{OWES} Pay it on Your card, then join.",
    # Warnings on New lesson: they don't stop the link
    "outside_hours" => "Outside your weekly hours.",
    "price_scope" => "Only one lesson's price can be lowered at a time. Pick this lesson only.",
    "price_fixed" => "The price of this lesson can't be changed now.",
    "text_too_long" => "Keep the title to 60 characters, the place to 120 and each note to 300.",
    # Editing a lesson's details
    "not_editable" => "That lesson can't be changed: it has ended, or it isn't booked.",
    "edit_scope" => "That isn't one of the ways to change this lesson.",
    "charge_distance" => "Choose whether to charge for the distance.",
    "place_charge_changed" => "What this place does to the price changed while you were here, so nothing is saved yet. Check it, then save again.",
    # Changing the booking page address
    "address_format" => "Use 3 to 30 lowercase letters, numbers and single hyphens, starting and ending with a letter or number.",
    "address_ours" => "HiCoach uses that address itself. Try another.",
    "address_taken" => "That address is taken. Try another.",
    # Chat
    "message_empty" => "Type a message.",
    "message_too_long" => "Keep a message to 2,000 characters.",
    # A student's or parent's, for something of another login: their app has no "schedule", as the coach's has.
    "lesson_not_yours" => "That lesson isn't one of yours.",
    "class_not_yours" => "That class isn't one of yours.",
    "request_not_yours" => "That request isn't one of yours.",
    "package_not_yours" => "That package isn't one of yours.",
    "payment_not_yours" => "That payment isn't one of yours.",
    "holiday_gone" => "That holiday isn't on your list any more.",
    "chat_not_found" => "That chat isn't one of yours.",
    "review_not_found" => "That review isn't there any more.",
    "coach_not_found" => "That coach's page isn't open.",
    "link_not_found" => "That link isn't right. Check it was copied in full, or ask your coach to send it again.",
    "child_not_found" => "That child isn't on your list.",
    "chat_with_yourself" => "You can't start a chat with yourself.",
    "card_unknown" => "That card can't be sent.",
    "card_student" => "Pick a student this person books for.",
    "report_reason" => "Say what happened, in up to 500 characters.",
    # The student app
    "number_needed" => "Add your WhatsApp number to send messages.",
    # The Invite list
    "invite_name" => "Type the student's name.",
    "invite_mobile" => "Type a mobile number with 8 to 15 digits.",
    "invite_not_found" => "That student isn't on your invite list.",
    # The student's link page
    "link_closed" => "This link has closed: it can't be accepted or declined any more.",
    "link_other_account" => "This link is for another HiCoach account.",
    "link_name" => "Type the name of the student the lesson is for.",
    "link_place_needed" => "Type where you'd like the lesson.",
    "link_place_fixed" => "The place for this lesson is already set.",
    "link_distance_unmeasured" => "The distance to that place couldn't be measured just now, so its price isn't known. Pick it again in a minute.",
    # Payments (slice 4)
    "nothing_to_withdraw" => "There is nothing to withdraw yet.",
    "bank_account_needed" => "Add your bank account before you withdraw.",
    "bank_unknown" => "Pick your bank from the list.",
    "bank_account_name" => "Type the name on the account, as your bank has it.",
    "bank_account_refused" => "Those bank details weren't accepted. Check the account number and the name on the account, then try again.",
    "payouts_off" => "Bank accounts can't be added here yet.",
    "bank_account_unavailable" => "Your bank account couldn't be saved just now. Try again in a minute.",
    # Google Calendar (slice 9)
    "calendar_off" => "Google Calendar can't be connected here yet.",
    "calendar_update" => "Update HiCoach to connect Google Calendar. In a browser, refresh the page.",
    "calendar_not_connected" => "Connect your Google Calendar first.",
    "calendar_pick" => "Pick calendars from your list.",
    "card_needed" => "Add a card first.",
    "book_own_page" => "This is your own booking page. Students book here.",
    "link_own" => "This is your own lesson link. Send it to your student to accept.",
    "book_closed" => "This coach isn't taking bookings here yet.",
    "book_sport" => "Pick one of the sports this coach teaches.",
    "book_court" => "Choose who books the court, or leave it for later.",
    "book_who" => "Pick who the lesson is for.",
    "book_times" => "Pick at least one time.",
    "book_times_most" => "Pick no more than 12 times.",
    "book_length" => "Pick how long the lesson is: 30 min, 1 h, 1 h 30 min or 2 h.",
    "book_overlap" => "Two of the times you picked overlap. Pick times that don't.",
    "book_custom_off" => "This coach doesn't take custom times. Pick one of the times shown.",
    "book_custom_time" => "Pick a custom time in 15-minute steps, 30 minutes to 2 hours long, for one lesson.",
    "book_class_size" => "Pick a class size this coach has for the sport.",
    "book_class_place" => "Pick the place for a group class, so your friends know where to go.",
    "book_asked_already" => "You've already asked for that time. It is on Home, under \"Waiting for your coach\".",
    "book_card_needed" => "Add a card before you book.",
    "child_name" => "Type your child's name, up to 80 characters.",
    "parent_remove" => "You can only remove a parent you added.",
    "book_card_declined" => "Your card was declined, so nothing is booked. Change your card, then book again.",
    # To a second press that waited for the first, whose card is what stopped it (Requests::BookingHolds.wait_for).
    "book_card_not_held" => "Your card was declined or couldn't be checked, so nothing is booked. Check your card, then try again.",
    # To one whose wait was stopped first. The other parent can read it too, so not "your card".
    "book_card_still_checked" => "The card is still being checked, so your request may or may not go through. Look at your lessons in a minute before you try again.",
    "account_stopped" => "Your account can't book right now. Message HiCoach on WhatsApp at #{WhatsappNumber.hicoach}.",
    # The coach's account is switched off (Identity::Access). The student is told no more than this.
    "coach_off" => "This coach isn't taking bookings on HiCoach right now.",
    "book_payment_owed" => "#{OWES} Pay it on Your card, then book.",
    "payment_owed" => "#{OWES} Pay it on Your card, then accept again.",
    "payment_not_taken" => "That payment didn't go through. Try a different card.",
    # Pressed on two screens at once, and the other one's payment took over (Student::CardPage.pay, Payments::Approval#finish).
    "payment_let_go" => "That payment may or may not have gone through. Look at Your card in a minute before you try again.",
    "card_not_saved" => "That card wasn't saved. Try adding it again.",
    "card_not_singapore" => "HiCoach only takes cards issued in Singapore. Use a card from a Singapore bank.",
    "card_unavailable" => "Cards can't be added right now. Try again in a minute.",
    "cards_off" => "Cards can't be added here yet.",
    "card_hold_unavailable" => "Your card couldn't be checked right now. Try again in a minute.",
    "card_declined" => "Your card was declined, so the lesson isn't booked. Change your card and accept again.",
    "card_needs_approval" => "Your bank wants you to approve this payment. Approve it, then accept again.",
    "nothing_to_approve" => "There is nothing to approve for this lesson.",
    "payment_not_approved" => "The payment wasn't approved. Try again, or use a different card.",
    # Coach set-up (slice 6)
    "sport_unknown" => "That sport isn't on HiCoach's list.",
    "sport_name" => "Type the sport's name, 2 to 40 letters.",
    "invalid_rate" => "Set a rate from #{LOWEST_RATE} to S$1,000 an hour.",
    "media_kind" => "That isn't a photo or a video.",
    "media_missing" => "The upload didn't arrive. Try again.",
    "media_unavailable" => "Uploads aren't working right now. Try again soon.",
    "places_unavailable" => "Place search isn't working right now. Type the place instead.",
    "detail_needs_place" => "Add the place first, then the court or meeting point.",
    "place_pick" => "Pick the place from the suggestions.",
    "distance_unmeasured" => "The distance to the new place couldn't be measured just now, so its distance charge isn't known. Try again in a minute.",
    "travel_unavailable" => "Google Maps isn't answering right now. Try again in a minute. This didn't use up your look for the month.",
    "travel_none_left" => "HiCoach has used its free look-ups on Google Maps for this month. Try again next month.",
    "travel_share_used" => "You've used your share of HiCoach's look-ups on Google Maps for this month. Try again next month.",
    "travel_used" => "You've already worked out your travel this month.",
    "place_not_found" => "That place couldn't be found. Search for it again.",
    "slow_down" => "That's a lot at once. Wait a minute, then try again.",
    "slow_down_today" => "That's a lot of places for one day. Try again tomorrow, or write to hello@hicoach.app.",
    "places_slow_down" => "That's a lot of searching. Wait a minute, then try again.",
    "places_sign_in" => "Sign in again to search for a place.",
    "price_applies_to" => "Pick who the new price is for.",
    "price_series" => "Pick the weekly lessons the new price is for.",
    "not_planned" => "That rise has already started or been called off.",
    # Packages (slice 5)
    "package_sport" => "Pick one of the sports you teach.",
    "package_hours" => "A package is 2 to 100 hours.",
    # shown_changed (Shown), for a package priced as a discount, a new rate, and a lesson the coach sends or books
    "package_does_other" => "Your rate has changed, so this package has another price and isn't saved yet. Check it and press again.",
    "price_does_other" => "What the new rate does to your weekly lessons has changed, so nothing is changed yet. Check it and press again.",
    "lesson_costs_other" => "The price of this lesson has changed, so it isn't sent or booked yet. Check it and press again.",
    "package_expiry" => "Credit can last from 4 to 104 weeks.",
    "package_payout" => "Pick Paid per lesson or Paid upfront.",
    "package_status" => "A package is on offer or paused.",
    "package_fixed" => "A package keeps its sport and its hours. Add another package instead.",
    "package_upfront" => "Paid upfront opens once HiCoach has verified you, or once a student has used every hour of a package.",
    "package_discount" => "Type a discount from 1% to 99%, in whole numbers.",
    "package_discount_rate" => "Set your hourly rate for this sport first.",
    "package_limit" => "You have 20 packages. Delete one before adding another.",
    # A coach's own promo codes (Coach::PromoCodes)
    "promo_word" => "A code is 4 to 20 letters and digits.",
    "promo_taken" => "That word is already a code. Pick another.",
    "promo_discount" => "Pick a whole percentage from 1 to 100, or an amount off from S$1 to S$1,000.",
    "promo_weekly" => "Pick which lessons of a weekly lesson get the discount: the first, every one, or 1 to 52 weeks.",
    "promo_uses" => "The most uses is a whole number, 1 or more.",
    "promo_day" => "Pick a last day from today on.",
    "promo_flag" => "Pick yes or no again.",
    "promo_limit" => "You have 20 codes running. Stop one before making another.",
    "promo_not_found" => "That isn't one of your codes.",
    "promo_class" => "A promo code can't be used for a group class. Take the code out to ask for the class.",
    "promo_no_card" => "A promo code comes off what your card pays, and your credit pays for this in full. Take the code out to book.",
    "package_paused" => "This package is paused. Put it back on offer before you send it.",
    "package_link_bought" => "A student has already bought through this link.",
    "package_link_closed" => "This package can't be bought through this link any more.",
    "package_not_offered" => "That package isn't on offer any more.",
    "package_owed" => "#{OWES} Pay it on Your card before you buy a package.",
    "package_renewing" => "This package is already renewing for you, so nothing is taken here. You usually have the new credit within an hour. If it takes longer than a day, we tell you.",
    "package_renewing_late" => "A payment for this package is still being checked with the bank. Until we know what became of it, nothing more is taken for this package. We tell you then.",
    # To a press that waited for the one before it, when that wait was stopped (Packages::Buy#locked).
    "package_still_checked" => "A payment for this package is still being checked, so it may or may not go through. Look here again in a minute before you pay.",
    "package_bought_other_link" => "You bought this package through another link, and you have the credit. Nothing more is taken.",
    "package_renewed" => "This package renewed by itself while you were paying, so nothing more was taken. You already have the new credit.",
    "package_renewed_sent_back" => "This package renewed by itself while you were paying, so you already have the new credit. This payment is going back to you in full.",
    "package_stopped" => "This payment was stopped because the package was about to renew by itself. Nothing was taken for it.",
    "package_stopped_sent_back" => "This payment was stopped because the package was about to renew by itself. It gave you no credit, and it is going back to you in full.",
    "package_card_needed" => "Add a card before you buy.",
    "renew_card_needed" => "Add a card to turn it on.",
    "package_renew_off" => "Packages don't renew automatically at the moment, so nothing was changed.",
    "package_renew_closed" => "This package can't renew automatically any more.",
    "package_card_declined" => "Your card was declined, so nothing was bought. Change your card and try again.",
    "package_card_changed" => "Your card changed while you were paying, so nothing was bought. Try again to pay with the new one.",
    "package_needs_approval" => "Your bank wants you to approve this payment.",
    "decline_money_changed" => "What happens to the money for this lesson has changed, so it isn't declined yet. Check it and press again.",
    "take_back_money_changed" => "What happens to the money for this lesson has changed, so your request isn't taken back yet. Check it and press again.",
    "link_does_other" => "The place or who books the court has changed, so this lesson isn't booked yet. Check it and press again.",
    "link_price_changed" => "What your card pays for this lesson changed. Check it and try again.",
    "package_price_changed" => "The price changed. Check the new price and try again.",
    "book_price_changed" => "The price changed. Check the new price and try again.",
    "amount_changed" => "The amount to pay changed. Check the new amount and try again.",
    "paynow_unavailable" => "PayNow couldn't be opened right now. Try again in a minute, or pay by card.",
    "paynow_promo_code" => "PayNow can't be used with a promo code. Pay by card, or take the code out.",
    "paynow_still_open" => "Your last PayNow code is still open. If you've paid it, your package shows here in a few minutes. " \
                           "If you haven't, try again in 10 minutes.",
    "paynow_not_in" => "Your payment hasn't reached us yet. If you've paid, don't pay again: refresh this page in a few minutes to see your package.",
    "paynow_sent_back" => "This package can't be bought through this link any more. Your money is going back to the bank account you paid from."
  }.freeze

  # The lowest rate a coach can set is the lowest card payment of the fee in force now (CoachSport.rate_range).
  # A press on a page or screen that is older than somebody's change: nothing is overwritten unseen, and what is there
  # now is shown with it. The same words in the app, on hicoach.app and in the admin panel.
  # who: "Ana Ong". where: "on Wed 23 Dec 2026, 3:06 pm", "on another phone or computer".
  def self.changed_since(who, where = nil)
    "Nothing was done: #{[ who, 'changed this', where ].compact.join(' ')}, after you opened it."
  end

  # shown_changed (Shown), when another card pays than the one the screen named.
  def self.card_changed(card) = "The card that pays is now #{card.label}, so nothing is done yet. Check it and press again."

  # shown_changed (Shown), when a student buys or books. things: what isn't as their screen said any more, nil for what
  # still is. undone: "bought". "The price and how long the credit lasts have changed, so nothing is bought yet. Check
  # them and press again."
  def self.shown_changed(things, undone)
    things = things.compact
    has, them = things.one? ? %w[has it] : %w[have them]
    "#{things.to_sentence.upcase_first} #{has} changed, so nothing is #{undone} yet. Check #{them} and press again."
  end

  def self.refusal(code)
    REFUSALS.fetch(code).sub(LOWEST_RATE) { money(CoachSport.rate_range.min) }
  end

  # Why a lesson can't be cancelled, moved or changed now. The other person may have cancelled it a moment ago.
  def self.lesson_refusal(code, lesson) = refusal(lesson.status == "cancelled" ? "already_cancelled" : code)

  # For a lesson moved since the page to cancel it, or to ask to move it, was opened. not_yet: what the press didn't do.
  def self.moved_since(starts_at, not_yet: "nothing is cancelled yet")
    "This lesson was moved to #{day_time(starts_at)}, so #{not_yet}. Check it and press again."
  end

  # A package's price is at least its own fee and at most S$1,000 for each of its hours (package_price).
  def self.package_price(min_cents, max_cents)
    "Set a price from #{money(min_cents)} to #{money(max_cents)}."
  end

  # A package priced before HiCoach's fee changed, which the fee now passes (package_price; Package#on_sale?).
  def self.package_under_fee(min_cents)
    "HiCoach's fee is now more than this package's price, so it can't be bought. Set a price of #{money(min_cents)} or more first."
  end

  # A discount that leaves less than the package's own fee (package_price).
  def self.package_discount_too_big(min_cents)
    "That discount leaves less than the package's #{money(min_cents)} fee. Choose a smaller discount."
  end

  # "10 hours of tennis".
  def self.package_title(hours, sport_name)
    "#{hours} hours of #{sport_name.downcase}"
  end

  # A sport students still hold credit for can't be removed (sport_has_credit).
  def self.sport_has_credit(sport_name)
    "Students still have #{sport_name.downcase} credit with you. You can stop teaching it once that credit is used or has expired."
  end

  # A sport with lessons or group classes still to come can't be removed (sport_in_use).
  def self.sport_in_use(sport_name, what = "lessons")
    "You have #{sport_name} #{what} still to come. Cancel them, or let them finish, first."
  end

  # A lesson link for a sport without its rate yet (rate_needed).
  def self.rate_needed(sport_name)
    "Set your hourly rate for #{sport_name} first."
  end

  # A rise's start date sooner than 14 days after the students are told (rise_date).
  def self.rise_date(earliest_on)
    "Pick a start from #{day(earliest_on)}, at least 14 days after your students are told."
  end

  # A file that isn't an allowed type (media_type).
  def self.media_type(kind)
    kind.to_s == "video" ? "Pick an MP4 or MOV video." : "Pick a JPG, PNG or HEIC photo."
  end

  # A file that is too big (media_size): "A video can be up to 100 MB."
  def self.media_size(kind, max_bytes)
    "A #{kind} can be up to #{max_bytes / 1.megabyte} MB."
  end

  # More times than the coach's reschedule limit allows (too_many_times).
  # For a student, about a coach who set "no reschedules" (spec, "Coach set-up, 7 Dec 2026"):
  # "Daniel doesn't take requests to move a lesson. Message Daniel, or cancel the lesson."
  def self.no_reschedules(coach_profile)
    coach = first_name(coach_profile.user.name)
    "#{coach} doesn't take requests to move a lesson. Message #{coach}, or cancel the lesson."
  end

  # Children (spec, "Parents and children", 9 Dec 2026).
  def self.child_birth_year(name) = "Choose #{name}'s birth year."
  # A weekly request for a time something else weekly of the coach's has in later weeks (book_weekly_taken).
  def self.book_weekly_taken(starts_at)
    "This coach already has a weekly lesson or class on #{starts_at.in_time_zone.strftime('%As')} at #{time(starts_at)}, so yours can't repeat every week. " \
      "Turn off \"Repeat every week\" to book it once, or pick another time."
  end

  # The other parent already asked for that time for the same child (book_asked_already).
  def self.other_parent_asked(parent, child)
    "#{first_name(parent)} already asked for that time for #{child}. It is on Home, under \"Waiting for your coach\"."
  end

  def self.child_twice(name) = "You already have a child called #{name}."
  def self.child_in_use(name) = "#{name} has had a lesson or class booked, so #{name} can't be removed."
  # The same for one of two parents (P53).
  def self.child_still_paid_for(name) = "You pay for a lesson or class of #{name}'s that is still to come. Once nothing is left to come, you can remove #{name}."

  # The coach chooses about a student who cancelled a class late, after somebody else took the place.
  def self.late_place_taken(name, payer)
    name, payer = first_name(name), first_name(payer)
    "There's nothing to choose any more: somebody took #{name}'s place, so #{payer} pays nothing for it."
  end

  # A second holiday for a child over the same days (holiday_overlaps).
  def self.child_holiday_overlaps(name) = "#{name} already has a holiday in those dates."

  # The age a child reaches this year, from the birth year (there is no birthday): "9 this year".
  def self.age_this_year(birth_year, now)
    "#{now.in_time_zone('Asia/Singapore').year - birth_year} this year"
  end

  # "Add another parent" (ParentLinks).
  def self.parent_limit(name) = "#{name} already has #{ParentLinks::MAX_PARENTS} parents, the most a child can have."

  # For a parent another parent removed, who still has the child on their list (Children.parent!).
  def self.not_parent(name)
    "You're no longer #{name}'s parent on HiCoach. To book for #{name} or change anything of #{name}'s, ask another of #{name}'s parents for a link."
  end

  # The same, for the coach who picks that parent for the child (LessonLinks::Form).
  def self.payer_not_parent(payer, name) = "#{first_name(payer)} can't book for #{name} any more. Choose another of #{name}'s parents."

  # A child's age for the coach: "9 this year" for a learner with a birth year, else nil (an adult,
  # or a child added before the birth year was asked).
  def self.learner_age(learner, now = Time.current)
    age_this_year(learner.birth_year, now) if learner.birth_year
  end

  def self.too_many_times(limit)
    limit == 1 ? "Offer one new time." : "Offer up to #{limit} times."
  end

  # The refusal for a time an active series holds (held_by_series), named by the learner:
  # "Ravi Nair's weekly lesson holds this time. Move or cancel that week's lesson first." No weekday:
  # a series moved for a period holds a time on another day.
  def self.held_by_series(series)
    "#{series.learner.name}'s weekly lesson holds this time. Move or cancel that week's lesson first."
  end

  # The same code for something weekly at a time the series has every week: "Grace Lee has a weekly lesson at this time,
  # Thursdays at 6:00 pm. Another weekly lesson or class can't take it unless you move or cancel Grace's weekly lesson
  # first." starts_at: one of the series' weeks at the time.
  def self.held_every_week(series, starts_at)
    "#{series.learner.name} has a weekly lesson at this time, #{weekday_plural(starts_at.in_time_zone.to_date.cwday)} at #{time(starts_at)}. " \
      "Another weekly lesson or class can't take it unless you move or cancel #{first_name(series.learner.name)}'s weekly lesson first."
  end

  # The refusal for a weekly lesson or class at a time a weekly class has (held_by_class), named by
  # the class and its weekday: "Your weekly class Beginners' clinic has this time every Wednesday.
  # Another weekly lesson or class can't take it."
  def self.held_by_class(class_series)
    "Your weekly class #{class_series.shown_title} has this time every #{class_series.weekday_name}. " \
      "Another weekly lesson or class can't take it."
  end

  # "from Wed 16 Dec to Wed 24 Feb, 11 lessons" (noun: "lesson" or "class").
  def self.run(first, last, count, noun = "lesson")
    "from #{day(first)} to #{day(last)}, #{count} #{noun.pluralize(count)}"
  end

  # Why something weekly stops where a weekly class starts. whose: "your" for the coach, "Daniel's"
  # for a student. "It stops there because your weekly class Beginners' clinic has this time from
  # Wed 3 Mar."
  def self.stops_for_class(class_series, class_from, whose: "your")
    "It stops there because #{whose} weekly class #{class_series.shown_title} has this time from #{day(class_from)}."
  end

  # A weekly lesson that ends (a Series::Ending::Summary), as one line: "Marcus's weekly lesson runs
  # from Wed 16 Dec to Wed 24 Feb, 11 lessons. It stops there because your weekly class Beginners'
  # clinic has this time from Wed 3 Mar." The reason is left out when no class is there any more.
  def self.series_ends(subject, ending, whose: "your")
    line = "#{subject} runs #{run(ending.first_at, ending.last_at, ending.lessons)}."
    ending.class_series ? "#{line} #{stops_for_class(ending.class_series, ending.class_from, whose: whose)}" : line
  end

  # The refusal (reschedule_waiting) while a change to a series waits for an answer: "A change to
  # Chloe's weekly lesson is already waiting for an answer."
  def self.series_change_waiting(series)
    "A change to #{first_name(series.learner.name)}'s weekly lesson is already waiting for an answer."
  end

  # Under the price on New lesson: whether the price includes a distance charge, and why not when it
  # doesn't (a Surcharges::Quote). student_picks: the place is left to the student.
  def self.surcharge_form_line(quote, student_picks: false)
    case quote.why
    when :charged then "Includes your #{money(quote.cents)} distance charge: the place is #{surcharge_band(quote.km, 'your')}."
    when :near then "No distance charge for this place."
    when :no_tiers then "No distance charge."
    when :no_start then "No distance charge: pick where your trips start in Settings to add one."
    when :no_place
      student_picks ? "Your distance charge is added if the place the student picks is far enough." : "Pick the place to see its distance charge."
    when :no_route then "Google Maps finds no route to this place, so no distance charge is added."
    else "The distance couldn't be measured just now, so no distance charge is added. Try again in a minute to include it."
    end
  end

  # Why a lesson that credit pays for can't move to a place with a distance charge (Lessons::EditDetails).
  def self.distance_needs_card(lesson, cents)
    payer = first_name(lesson.payer.name)
    "This place has a #{money(cents)} distance charge, which is always paid by card, and #{payer} has no saved card. " \
      "Ask #{payer} to add a card in HiCoach, then change the place."
  end

  # A price for one booked lesson that isn't lower than its own, or is under the lowest there is (Lessons::LowerPrice).
  def self.price_lower(lesson, lowest_cents)
    "This lesson is #{money(lesson.rate_cents)} an hour, and its price can only go down. Set it from #{money(lowest_cents)} to #{money(lesson.rate_cents)}."
  end

  # Before the coach saves a new place (Lessons::EditDetails#place_charge): "This place has a S$30 distance charge. It
  # was S$10. When you save, Lisa is told and pays it by card." each: the change is for several lessons.
  def self.distance_charge_change(lesson, cents, each: false)
    a_lesson = " a lesson" if each
    after = if lesson.payer.nil? then "When you save, the lesson link shows the new price."
    else "When you save, #{first_name(lesson.payer.name)} is told#{' and pays it by card' if cents.positive?}."
    end
    "#{distance_charge_now(lesson, cents, a_lesson)} #{after}"
  end

  def self.distance_charge_now(lesson, cents, a_lesson = nil)
    now = cents.zero? ? "There is no distance charge any more." : "This place has a #{money(cents)} distance charge#{a_lesson}."
    was = "It was #{money(lesson.surcharge_cents)}#{a_lesson}." if lesson.surcharge_cents.positive?
    [ now, was ].compact.join(" ")
  end
  private_class_method :distance_charge_now

  # Whether anyone else pays the new place's charge, when somebody's card was charged for the lesson link already
  # (Lessons::EditDetails#charge_choice): the switch's label, the line above it, and the one under it while it is on and
  # off. keeps_cents: what the one who paid pays either way.
  def self.distance_charge_choice(lesson, cents, keeps_cents:)
    was_cents = lesson.price_cents + lesson.surcharge_cents
    stays = "the distance charge stays #{money(lesson.surcharge_cents)}"
    { label: "Charge #{money(cents)} for the distance",
      line: distance_charge_now(lesson, cents),
      on_line: "Someone's card was already charged for this lesson, so they keep their price of #{money(keeps_cents)}. " \
               "Anyone else who accepts pays #{money(lesson.price_cents + cents)}.",
      off_line: if keeps_cents != was_cents then "Someone's card was already charged for this lesson, so they keep their price of #{money(keeps_cents)}. " \
                                                 "Anyone else who accepts pays #{money(was_cents)}: #{stays}."
                elsif lesson.surcharge_cents.zero? then "Everyone pays #{money(was_cents)}. There is no travel fee for this lesson."
                else "Everyone pays #{money(was_cents)}: #{stays}."
                end }
  end

  # Under the place picked on the coach's booking page: "Daniel adds a S$30 distance charge to each
  # lesson here, because the place is 5 km or more from where Daniel's trips start. It isn't charged
  # if the lesson is cancelled." nil when the coach charges nothing for any place.
  # classes: the coach has group classes a student can start, which split the charge.
  def self.surcharge_booking_line(coach_profile, quote, classes: false)
    first = first_name(coach_profile.user.name)
    if quote.charged?
      "#{first} adds a #{money(quote.cents)} distance charge to each lesson here, because the place is " \
        "#{surcharge_band(quote.km, "#{first}'s")}. " + surcharge_no_trip_line(coach_profile, late: "you cancel late") +
        (classes ? " A group class splits it among the students." : "")
    elsif %i[near no_route].include?(quote.why)
      "No distance charge for this place."
    end
  end

  # Asking was refused because the charge is now more than the page showed.
  def self.book_charge_changed(coach_profile, quote)
    "#{first_name(coach_profile.user.name)}'s distance charge for this place is now #{money(quote.cents)} a lesson. " \
      "Pick the place again to see it, then ask."
  end

  # Asking was refused because the coach now charges it when no trip is made too, and the page said they don't.
  def self.book_charge_no_trip(coach_profile)
    "#{first_name(coach_profile.user.name)}'s distance charge for this place is now also charged if you cancel late or the lesson is " \
      "cancelled for bad weather, so nothing is booked yet. Pick the place again to see it, then ask."
  end

  # "5 km or more from where your trips start", "... where Daniel's trips start".
  def self.surcharge_band(km, whose)
    "#{km} km or more from where #{whose} trips start"
  end

  # What happens to a lesson's distance charge when no trip is made. late: "you cancel late" on
  # the student's pages, "the student cancels late" on the coach's.
  def self.surcharge_no_trip_line(lesson, late:)
    if lesson.surcharge_when_no_trip then "It is still charged if #{late} or the lesson is cancelled for bad weather."
    else "It isn't charged if the lesson is cancelled."
    end
  end

  # 8000 -> "S$80", 9650 -> "S$96.50", 148_600 -> "S$1,486".
  # A lesson card's money line: only what the coach earns, "You earn S$76.12" (Joshua, 9 Dec 2026).
  # What the student's card pays is on the lesson's own page.
  # code: the word of the coach's own promo code that came off the lesson, when one did: "You earn S$37.56
  # with SUMMER10". hicoach_cents: HiCoach's part for one of its own codes (rule 16): "You earn S$76.12
  # (HiCoach paid S$38.56)" reads "pays" here, as the lesson is still to come.
  def self.card_money_line(receives_cents, code: nil, hicoach_cents: 0)
    return "You earn #{money(receives_cents)} (HiCoach pays #{money(hicoach_cents)})" if hicoach_cents.positive?

    "You earn #{money(receives_cents)}#{" with #{code}" if code}"
  end

  # The same on a weekly request: "You earn S$76.12 per lesson paid by card", and "..., before your
  # code SUMMER10" when the student used one.
  def self.weekly_money_line(receives_cents, code: nil)
    "You earn #{money(receives_cents)} per lesson paid by card#{", before your code #{code}" if code}"
  end

  # A price a promo code came off, as the one who pays reads it (spec, "Promo codes", rule 16): "S$40 (S$40
  # off with SUMMER10)".
  def self.promo_price(after_cents, off_cents, word) = "#{money(after_cents)} (#{money(off_cents)} off with #{word})"

  # The same for a lesson's payment (Lessons::Payment), nil when no code takes anything off. A card's part
  # that the code brings under the minimum charge says so (rule 9).
  def self.promo_price_of(payment, whose: "your")
    return unless payment.promo_off_cents.positive?

    promo_price(payment.card_lesson_cents, payment.promo_off_cents, payment.promo_code.code) + raised_words(payment, whose)
  end

  # What the card pays for a lesson: "S$40 (S$40 off with SUMMER10)", or "S$80"; and why, when it is raised to the
  # lowest card payment. whose: "Lisa's", for the other parent.
  def self.card_price_of(payment, whose: "your")
    promo_price_of(payment, whose: whose) || money(payment.lesson_part_cents) + raised_words(payment, whose)
  end

  def self.raised_words(payment, whose)
    return "" unless payment.raised?

    ". #{least_payment(payment.fee)}, so #{whose} card pays #{money(payment.card_cents)}"
  end
  private_class_method :raised_words

  # Why a card pays more than a lesson's price: the lowest card payment (spec, "Telling people about the
  # minimum charge"). fee: the lesson's own, or Fees.now for one still to be made.
  def self.least_payment(fee) = "HiCoach doesn't allow a payment below #{money(fee.minimum_charge_cents)}"

  # The same, for a lesson asked for that costs less (Lessons::Payment).
  def self.least_line(payment)
    "#{least_payment(payment.fee)}, so a lesson that costs less takes #{money(payment.card_cents)} from your card."
  end

  # What a code would do to the lesson it comes off, on the booking page before asking.
  def self.promo_lesson(payment, first_of_several:)
    "#{first_of_several ? 'Your first lesson is' : 'This lesson is'} #{promo_price_of(payment)}." \
      "#{' A code comes off one lesson.' if first_of_several}" \
      "#{promo_most(payment.promo_code, payment.lesson_part_cents, payment.lesson.promo_most_cents)}"
  end

  # Why one of HiCoach's codes takes off less than it says, for whoever pays.
  def self.promo_most(code, price_cents, most)
    " #{code.code} takes at most #{money(most)} off a lesson." if PromoCodes::Price.limited?(code, price_cents, most: most)
  end
  private_class_method :promo_most

  # The same for a weekly lesson of that price: which of its lessons get the discount (rule 4).
  def self.promo_weekly(code, price_cents, most: PromoCodes::HICOACH_MOST_CENTS)
    off = PromoCodes::Price.off_cents(code, price_cents, most: most)
    which = case code.weekly_weeks
    when nil then "Every lesson is"
    when 1 then "The first lesson is"
    else "Lessons in the first #{code.weekly_weeks} weeks are"
    end
    "#{which} #{promo_price(price_cents - off, off, code.code)}#{'. After that, ' + money(price_cents) + ' a lesson' if code.weekly_weeks}." \
      "#{promo_most(code, price_cents, most)}"
  end

  # What the coach reads of a package bought with their own code: "Lisa used your code SUMMER10: S$40 off."
  def self.promo_used(payer_name, word, off_cents) = "#{first_name(payer_name)} used your code #{word}: #{money(off_cents)} off."

  def self.money(cents)
    dollars, rest = cents.divmod(100)
    text = "S$#{dollars.to_fs(:delimited)}"
    rest.zero? ? text : "#{text}.#{format('%02d', rest)}"
  end

  # "S$80", and "-S$80" when a chargeback took an amount below zero.
  def self.signed_money(cents) = cents.negative? ? "-#{money(-cents)}" : money(cents)

  # A lesson moved from v1 says whether v1 was paid for it, in place of a payment line v2 has no
  # records for (Joshua, 21 Dec 2026). nil for a lesson v2 made, and where the import had nothing to say.
  def self.old_app_paid(lesson)
    { true => "Paid in the old app", false => "Not paid in the old app" }[lesson.paid_in_old_app]
  end
  # On the page of a finished lesson where the import had nothing to say (Lesson#money_unclear_in_old_app?).
  OLD_APP_HANDLED = "Handled in the old app".freeze

  # What a cancelled lesson costs when the coach didn't show up. One the old app took the money for isn't free yet:
  # HiCoach gives that money back (Lesson.old_app_money_back).
  def self.no_show_money(lesson) = lesson.paid_in_old_app ? old_app_money_back : "Nothing is charged."

  # In place of "Nothing is charged." what names the lesson, where there are more than one.
  def self.old_app_money_back(what = "It") = "#{what} was paid for in the old app, so HiCoach gives the money back."

  # The same for the coach.
  def self.old_app_money_back_to(payer) = "HiCoach gives #{payer} back what was paid for it in the old app."

  # The same where several lessons are cancelled at once: "HiCoach gives Lisa back what was paid in the old app for Fri 18 Dec."
  def self.old_app_money_back_for(payer, lessons)
    "HiCoach gives #{payer} back what was paid in the old app for #{lessons.map { day(_1.starts_at) }.to_sentence}."
  end

  # Then what is said of the rest of them.
  def self.others_not_charged(payer, count) = "#{payer} isn't charged for the other #{count == 1 ? 'lesson' : "#{count} lessons"}"

  # Before a holiday that cancels such a lesson is set: taking the holiday away doesn't bring it back (Lesson#old_app_money_back?).
  OLD_APP_STAYS_CANCELLED = "The lesson stays cancelled, even if the holiday is removed.".freeze

  # After "It was a late cancellation.", when a promo code left nothing to charge: "FREE2 took off the whole price, so
  # nothing is charged." (Lessons::Payment#late_free_code).
  def self.code_paid_all(*codes) = "#{codes.to_sentence} took off the whole price, so nothing is charged."

  # What a lesson that went ahead costs, as part of a sentence: "it is charged in full" (it: what the sentence calls the
  # lesson), "1 h of credit is used", or "30 min of credit is used and S$40 is charged".
  def self.full_charge(lesson, now:, it: "it")
    payment = Lessons::Payment.new(lesson, now: now)
    return "#{it} is charged in full" if payment.credit_minutes.zero?

    "#{credits(payment.credit_minutes)} is used#{" and #{money(payment.card_cents)} is charged" if payment.card_cents.positive?}"
  end

  # Credit is always shown in hours and minutes, and takes a singular verb ("is used", "goes back"):
  # 60 -> "1 h of credit", 45 -> "45 min of credit", 90 -> "1 h 30 min of credit".
  def self.credits(minutes)
    "#{duration(minutes)} of credit"
  end

  # 5 -> "5 min", 60 -> "1 h", 75 -> "1 h 15 min".
  def self.duration(minutes)
    hours, rest = minutes.divmod(60)
    [ ("#{hours.to_fs(:delimited)} h" if hours.positive?), ("#{rest} min" if rest.positive? || hours.zero?) ].compact.join(" ")
  end

  # A lesson's length before a noun: whole hours in hours, else minutes. 60 -> "1-hour",
  # 120 -> "2-hour", 90 -> "90-minute".
  def self.lesson_length(minutes)
    hours, rest = minutes.divmod(60)
    rest.zero? ? "#{hours}-hour" : "#{minutes}-minute"
  end

  # Asked when they press Pay for a package they paid for, or that renewed, minutes ago (Packages::Buy.just_paid). left: what
  # they have of it in all, in minutes; lessons booked already can take all of it.
  def self.package_just_bought(paid, left:)
    how = paid.renewed_from_id ? "This package just renewed by itself" : "You just bought this package"
    credit = left.positive? ? "you have #{duration(left)} of it left" : lessons_use_all(paid)
    "#{how}, at #{time(paid.paid_at)}, and #{credit}. Are you sure you want to buy another? Nothing has been taken."
  end

  # "You still have 7 h of this package. It expires on 8 Dec 2027.", or "1 h of it expires on 1 Oct." when only part of it
  # expires first. left: Credits.package_balance.
  def self.package_left(left, now:)
    part = "#{duration(left.expiring_minutes)} of it" if left.expiring_minutes < left.minutes
    "You still have #{duration(left.minutes)} of this package. #{part || 'It'} expires on #{Credits.expiry_day(left.expires_on, now)}."
  end

  # Said when they pay for it again all the same, before anything is taken (Packages::Buy::HAVE_SOME).
  def self.package_have_some(left, now:) = "#{package_left(left, now: now)} Nothing has been taken."

  # The same question from a page opened before they paid, when lessons use all of that credit. paid: the newest purchase.
  def self.package_all_booked(paid, now:) = "#{package_booked_up(paid, now: now)} Nothing has been taken."

  # That, as the package's page says it.
  def self.package_booked_up(paid, now:)
    how = paid.renewed_from_id ? "This package renewed by itself" : "You bought this package"
    at = paid.paid_at.in_time_zone
    "#{how} #{"on #{day(at)} " unless at.to_date == now.in_time_zone.to_date}at #{time(at)}, and #{lessons_use_all(paid)}."
  end

  # Of a package with none left: lessons hold all of it, booked, or asked for while the coach hasn't answered.
  def self.lessons_use_all(paid) = "lessons you have booked#{" or asked for" if paid.credit_batch&.waiting_for_coach?} use all of its credit"

  # "9:20 am", Singapore time.
  def self.time(time)
    time.in_time_zone.strftime("%-l:%M %P")
  end

  # "Thu 31 Dec", from a date, a time or a DateTime (times in Singapore time). A Date stays the same
  # day: Date#in_time_zone is its midnight in Singapore.
  def self.day(date_or_time)
    date_or_time.in_time_zone.to_date.strftime("%a %-d %b")
  end

  # The same for a day that can be long ago: one of an earlier year than now says its year, "Fri 12 Dec 2025".
  def self.past_day(date_or_time, now)
    date = date_or_time.in_time_zone.to_date
    date.year < now.in_time_zone.year ? "#{day(date)} #{date.year}" : day(date)
  end

  # "Fri 12 Dec 2025, 11:00 am": past_day with its time.
  def self.past_day_time(time, now) = "#{past_day(time, now)}, #{time(time)}"

  # "8 Dec 2027", from a date.
  def self.day_year(date)
    date.strftime("%-d %b %Y")
  end

  # As the app says it. provider: "google" or "apple".
  def self.provider_unavailable(provider) = "#{provider.capitalize} sign-in isn't available right now. Try again in a minute."

  # "Sat 12 Dec, 11:00 am".
  def self.day_time(time)
    "#{day(time)}, #{time(time)}"
  end

  # Until when something can be answered: "1:00 pm", or "Fri 25 Dec, 12:30 am" when that isn't the day it was asked on.
  def self.until_time(time, asked_at:)
    time.in_time_zone.to_date == asked_at.in_time_zone.to_date ? time(time) : day_time(time)
  end

  # "6:00 to 7:00 pm", or "11:30 am to 12:30 pm" across noon (times in Singapore time).
  def self.times(from, to)
    first = time(from)
    first = first.delete_suffix(" #{to.in_time_zone.strftime('%P')}") if from.in_time_zone.strftime("%P") == to.in_time_zone.strftime("%P")
    "#{first} to #{time(to)}"
  end

  # 1 (Monday) to 7 (Sunday) -> "Mondays" ... "Sundays".
  def self.weekday_plural(weekday)
    "#{WEEKDAY_NAMES.fetch(weekday - 1)}s"
  end

  # 1 (Monday) to 7 (Sunday) -> "Mon" ... "Sun".
  def self.weekday_short(weekday)
    WEEKDAY_NAMES.fetch(weekday - 1).first(3)
  end

  # What a form says before it takes a time others asked for (Requests::DeclineCompeting.asking):
  # "James Wu and Priya Lim asked for a time this class takes. Creating the class declines those
  # requests and says the time is taken." nil when nobody did.
  def self.declines(names, noun, doing)
    return if names.empty?

    "#{names.to_sentence(last_word_connector: ' and ')} asked for a time this #{noun} takes. #{doing} declines " \
      "#{names.one? ? 'that request' : 'those requests'} and says the time is taken."
  end

  # How a line that names several people says each one: by first name, or by full name for people who
  # share a first name (spec, 7 Dec 2026): { "Sarah Koh" => "Sarah Koh", "Sarah Chen" => "Sarah Chen",
  # "Lisa Moh" => "Lisa" }.
  def self.line_names(full_names)
    shared = full_names.uniq.group_by { first_name(_1) }.select { |_, names| names.size > 1 }.keys
    full_names.uniq.to_h { [ _1, shared.include?(first_name(_1)) ? _1 : first_name(_1) ] }
  end

  # A coach's cancellation's detail (Cancellation::DETAILS), in the words of the cancel sheet: for
  # reason student (the student asked) the student's side, for coach the coach's own. nil without one.
  CANCEL_DETAILS = {
    "student" => { "cant_make_it" => "Can't make it anymore", "family_emergency" => "Family emergency", "unwell" => "Feeling unwell" },
    "coach" => { "unwell" => "Sick", "family_emergency" => "Family emergency", "cant_make_it" => "No longer able to make it" }
  }.freeze

  def self.cancel_detail(reason, detail)
    CANCEL_DETAILS.dig(reason.to_s, detail.to_s)
  end

  # "Lisa" from "Lisa Moh"; "the student" for a lesson link's "New student", which is a placeholder
  # and not a name (issue #258). A sentence that may start with it goes through Copy.sentences.
  # A title keeps the word after it: "Mrs Lee" from "Mrs Lee Hui Min", and an emoji in front is passed over: "Mia"
  # from "👧 Mia". The comma of "Tan, Wei Ming" is left out: "Tan" (short_name.dart does the same).
  def self.first_name(name)
    return "the student" if name == LessonLinks::Create::NEW_STUDENT

    words = name.to_s.split
    words = words.drop_while { !_1.match?(/\p{L}/) }.presence || words
    short = words.first&.match?(TITLE) ? words.first(2).join(" ") : words.first
    short&.delete_suffix(",")
  end

  # The letter in the circle of someone with no photo: the first letter with the signs that belong to it, "மீ" from
  # "மீனா", or the first character of a name without one. An emoji is several codes, never cut in two.
  def self.initial(name) = name.to_s[/\p{L}\p{M}*/] || name.to_s.grapheme_clusters.first.to_s

  TITLE = /\A(mr|mrs|ms|miss|mdm|madam|dr|prof|coach|uncle|auntie|aunty)\.?\z/i

  # A weekly lesson or class now leaves out other weeks, or stops at another one, than the screen said (Shown).
  def self.other_weeks(noun) = "The weeks of this weekly #{noun} have changed, so nothing is done yet. Check them and press again."

  # How a message or an email opens: "Hi Lisa", or "Hi" for someone who has given no name yet.
  def self.hi(name) = name == LessonLinks::Create::NEW_STUDENT ? "Hi" : "Hi #{first_name(name)}"

  # Starts each sentence with a capital: "the student isn't charged. the hold…" reads
  # "The student isn't charged. The hold…". A name that opens a sentence is already capitalised.
  def self.sentences(text)
    text&.gsub(/(\A|[.?!] )(\p{Ll})/) { "#{::Regexp.last_match(1)}#{::Regexp.last_match(2).upcase}" }
  end

  # Rain on the coach's lesson card (spec, "Weather on the lesson card"). The forecast and the rain
  # check may say "rain"; cancellations and reports keep "weather" (Decided, 8 Dec 2026).
  # NEA's forecast comes in words, never a percentage (Joshua, 12 Dec 2026: "let's just use NEA's
  # forecast"). Coaches only want to know whether it will rain (9 Dec 2026), so the card shows NEA's
  # words when they mean rain, "Thundery showers", and otherwise "No rain forecast".
  def self.rain_forecast(words)
    Rain.wetness(words).positive? ? rain_words(words) : "No rain forecast"
  end

  # The lesson's page: "NEA's forecast: thundery showers" or "NEA's forecast: no rain".
  def self.rain_line(words)
    "NEA's forecast: #{Rain.wetness(words).positive? ? rain_words(words).downcase : "no rain"}"
  end

  # NEA's words in sentence case, without the "(Day)" or "(Night)" its 2-hour forecast adds:
  # "Thundery Showers" reads "Thundery showers".
  def self.rain_words(text)
    text.to_s.sub(/\s*\((?:day|night)\)\s*\z/i, "").squish.downcase.upcase_first
  end
  private_class_method :rain_words

  # The card's one line, beside a rain-cloud icon: "Thundery showers · rain in the last hour", "No
  # rain forecast", or "No rain as of 3:55 pm" alone. NEA's readings come some minutes late, so a dry
  # card says which time it is for (Joshua, 11 Dec 2026). The place is left out: it is on the line
  # above. Once the lesson has started: "Thundery showers · no rain in the hour before".
  def self.rain_card_line(forecast, rained, as_of: nil, started: false)
    check = "#{"no " unless rained}rain #{started ? "in the hour before" : rain_when(rained, as_of)}" unless rained.nil?
    [ forecast, check ].compact.join(" · ").upcase_first.presence
  end

  def self.rain_check_line(place, rained, as_of: nil, started: false)
    "#{rained ? "Rain" : "No rain"} near #{place} #{started ? "in the hour before the start" : rain_when(rained, as_of)}"
  end

  def self.rain_when(rained, as_of) = rained ? "in the last hour" : "as of #{time(as_of)}"
  private_class_method :rain_when

  def self.rain_ask_label(first_name)
    "Ask #{first_name} about the court"
  end

  # Under "Rain near Farrer Park Tennis Centre in the last hour", on the notice the app shows over any
  # screen: which lesson or class it is about.
  def self.rain_notice_line(event)
    what = event.is_a?(GroupClass) ? "class, #{event.shown_title}" : "lesson with #{event.coach_profile.short_name(event.learner.name)}"
    "Before your #{time(event.starts_at)} #{what}."
  end

  # The message the coach can send; they see it first and can change it.
  def self.rain_ask_message(name, place, starts_at)
    "#{hi(name)}, it has rained near #{place} in the last hour. How does the court look? "       "Is our #{time(starts_at)} lesson still on?"
  end

  # What a line calls a person's calendar (spec, slice 9's choice 12): "Google Calendar" when every
  # calendar the line names is Google's, "calendar" when one of them is an iPhone's.
  def self.calendar_name(google) = google ? "Google Calendar" : "calendar"

  # The Account row's line and the coach's Schedule label, from the person's connection (CalendarConnection.of);
  # nil for none, and for a Google connection that lost its access, whose own "Access lost" line stands alone.
  CALENDAR_LABELS = { "google" => "Google Calendar connected", "iphone" => "Apple Calendar connected" }.freeze
  # An iPhone that hasn't sent for a day (HiCoach not opened, calendar access taken away, or a new phone) says since when:
  # what the person added there since isn't known.
  def self.calendar_label(connection, now: Time.current)
    return if connection.nil? || connection.access_lost?
    return "Apple Calendar: last sent #{day(connection.busy_read_at)}" if connection.iphone? && connection.busy_read_at&.before?(now - 1.day)

    CALENDAR_LABELS[connection.provider]
  end

  # The label on a busy block on the coach's Schedule, from the provider of the connection the busy times came
  # from (CalendarConnection.of), so the app never chooses; nil with no calendar connected.
  BUSY_LABELS = { "google" => "Busy · Google Calendar", "iphone" => "Busy · Apple Calendar" }.freeze
  def self.busy_label(connection) = (BUSY_LABELS[connection.provider] if connection)

  # The warning on New lesson, and on a request, when the coach's calendar is busy then. at: of several times or
  # weeks, the ones it is busy at: "Your Google Calendar is busy on Wed 20 Jan and Wed 27 Jan."
  def self.calendar_busy(google:, at: nil) = "Your #{calendar_name(google)} is busy #{at ? "on #{at.to_sentence}" : 'then'}."

  # The line saying which calendars the lesson leaves, or nil when nobody has connected one.
  # students: the first names of the students whose calendars are connected. google: every calendar
  # named is Google's (CalendarConnection.all_google?).
  def self.calendar_line(coach_connected:, students:, google:, plural: false)
    name = calendar_name(google)
    plural ? plural_calendar_line(coach_connected, students.any?, name) : single_calendar_line(coach_connected, students.first, name)
  end

  # The line for one student's lessons leaving the calendars (a series cancelled from a lesson on), or
  # nil when nobody has connected one. student: the student's first name when connected, else nil.
  def self.lessons_calendar_line(coach_connected:, student:, google:)
    name = calendar_name(google)
    if coach_connected && student then "The lessons leave your #{name} and #{student}'s."
    elsif coach_connected then "The lessons leave your #{name}."
    elsif student then "The lessons leave #{student}'s #{name}."
    end
  end

  def self.single_calendar_line(coach_connected, student, name)
    if coach_connected && student then "The lesson leaves your #{name} and #{student}'s."
    elsif coach_connected then "The lesson leaves your #{name}."
    elsif student then "The lesson leaves #{student}'s #{name}."
    end
  end

  def self.plural_calendar_line(coach_connected, students, name)
    if coach_connected && students then "The lessons leave your #{name} and your students'."
    elsif coach_connected then "The lessons leave your #{name}."
    elsif students then "The lessons leave your students' #{name}s."
    end
  end

  private_class_method :single_calendar_line, :plural_calendar_line
end
