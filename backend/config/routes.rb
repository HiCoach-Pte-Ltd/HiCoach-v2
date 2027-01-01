Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check
  # The same for the background jobs, which the check above knows nothing about (JobsHealth).
  get "up/jobs", to: "jobs_health#show", format: false

  # What Apple reads to check that this address is HiCoach's, before Apple Pay works on it.
  get ".well-known/apple-developer-merchantid-domain-association", to: "web/apple_pay#domain_file", format: false

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Devise is used for password checks and JWT auth only; it adds no routes of its own.
  devise_for :users, skip: :all

  namespace :api do
    namespace :v1, defaults: { format: :json } do
      # The app's "Update required" check, asked before sign-in (AppVersion).
      resource :app_version, only: :show, format: false
      resources :sessions, only: :create, format: false do
        collection do
          post :google
          post :apple
          post "apple/callback", to: "apple_callbacks#create"
          # "Sign out on all phones": every sign-in, not only this one (session, below).
          delete "", action: :destroy_all
        end
      end
      resource :session, only: :destroy, format: false
      resources :password_resets, only: :create, format: false do
        post :finish, on: :collection
      end
      resources :sign_in_codes, only: :create, format: false do
        post :finish, on: :collection
      end
      resource :me, only: %i[show update], controller: "me", format: false do
        post :password, to: "passwords#create"
        # The notification settings screen (slice 8, piece 10): the coach's daily briefing switch.
        resource :notifications, only: %i[show update], controller: "notification_settings", format: false
        # A parent takes over the login of one of the old app's students under 18 (Identity::ParentTakesOver).
        post :parent, to: "parent_takeovers#finish"
        post "parent/code", to: "parent_takeovers#create"
      end
      resource :live_ticket, only: :create, format: false
      # The token goes in the body (POST and DELETE), never in the address, which is logged.
      resource :devices, only: %i[create destroy], format: false
      # Apple Calendar on the iPhone (PhoneCalendars), for coaches and students alike.
      put "calendar/phone", to: "calendar_phones#update", format: false
      put "calendar/phone/busy", to: "calendar_phones#busy", format: false
      post "calendar/phone/sync", to: "calendar_phones#sync", format: false
      delete "calendar/phone", to: "calendar_phones#destroy", format: false
      # Google's answer, back in the app, which finishes connecting with its own sign-in.
      post "calendar/google/finish", to: "google_calendars#finish", format: false
      # The list of notices and the bell's number (slice 8, piece 12).
      resources :notifications, only: :index, format: false do
        get :unread, on: :collection
        post :read, on: :member
      end
      resources :places, only: %i[index create], format: false do
        # What is typed goes in the body, out of the address, which servers log; the GET is for older apps.
        post :search, on: :collection, action: :index
      end
      namespace :student do
        resource :profile, only: :create, format: false
        resource :home, only: :show, format: false
        # Find a coach, as hicoach.app/explore (Api::V1::Student::ExploreController).
        resource :explore, only: :show, format: false, controller: "explore"
        resources :lessons, only: %i[index show], format: false do
          get :history, on: :collection
          # Changing a lesson (Api::V1::Student::LessonChangesController).
          member do
            get :cancel, to: "lesson_changes#cancel_sheet"
            post :cancel, to: "lesson_changes#cancel"
            get :move, to: "lesson_changes#move_sheet"
            post :move, to: "lesson_changes#move"
            post :take_back, to: "lesson_changes#take_back"
            post "requests/:request_id/accept", to: "lesson_changes#accept"
            post "requests/:request_id/decline", to: "lesson_changes#decline"
            post "requests/:request_id/take_back", to: "lesson_changes#take_back_request"
            # Reporting weather (Api::V1::Student::WeatherReportsController).
            get :weather, to: "weather_reports#show"
            post :weather, to: "weather_reports#create"
            # Reporting that the coach didn't show up, and taking it back (Api::V1::Student::NoShowsController).
            get :no_show, to: "no_shows#show"
            post :no_show, to: "no_shows#create"
            post "no_show/take_back", to: "no_shows#take_back"
            # Reporting a problem with the lesson (a disagreement), and its photos and PDFs: an upload link, adding them
            # to words already sent, and opening one (Api::V1::Student::DisagreementsController).
            get :disagreement, to: "disagreements#show"
            post :disagreement, to: "disagreements#create"
            post "disagreement/files", to: "disagreements#start_file"
            put "disagreement/files", to: "disagreements#add_files"
            get "disagreement/files/:file_id", to: "disagreements#file"
          end
        end
        # A weekly request's own page, and taking it back (Api::V1::Student::WeeklyRequestsController).
        resources :weekly_requests, only: :show, format: false do
          post :take_back, on: :member
        end
        # A lesson the coach sent, by its link's code, and declining it (Api::V1::Student::LessonLinksController).
        resources :lesson_links, only: :show, param: :code, format: false do
          post :decline, on: :member
          post :accept, on: :member
          post :place, on: :member
        end
        # A group class by its id, joining it or its waiting list, giving up a place and leaving the waiting list
        # (Api::V1::Student::GroupClassesController).
        resources :group_classes, only: :show, format: false do
          member do
            post :join
            post :wait
            post :leave
            post :wait_way
            post :stop_waiting
            # Reporting that the coach didn't show up for one learner's place, and taking it back (ClassNoShowsController).
            get :weather, to: "class_weather_reports#show"
            post :weather, to: "class_weather_reports#create"
            get :no_show, to: "class_no_shows#show"
            post :no_show, to: "class_no_shows#create"
            post "no_show/take_back", to: "class_no_shows#take_back"
            # Reporting a problem with that place once the report is answered (a disagreement), with photos and PDFs, by
            # the place's id (ClassDisagreementsController).
            get "disagreements/:place_id", to: "class_disagreements#show"
            post "disagreements/:place_id", to: "class_disagreements#create"
            post "disagreements/:place_id/files", to: "class_disagreements#start_file"
            put "disagreements/:place_id/files", to: "class_disagreements#add_files"
            get "disagreements/:place_id/files/:file_id", to: "class_disagreements#file"
          end
        end
        # The person's chats, by the coach's address, as on hicoach.app/chat/daniel-reyes (Api::V1::Student::ChatsController).
        resources :chats, only: %i[index show], param: :slug, format: false do
          get :unread, on: :collection
          member do
            post :read
            post :messages, action: :create
            post :report
            post :block
            delete :block, action: :unblock
          end
        end
        # "Your packages", and turning a package's auto-renew off and on (Api::V1::Student::PackagesController).
        resources :packages, only: :index, format: false do
          member do
            post :auto_renew_off, action: :off
            post :auto_renew_on, action: :on
          end
        end
        # A package the coach sent, by its link's code, buying it, and the bank's approval when it wants one
        # (Api::V1::Student::PackageLinksController).
        resources :package_links, only: :show, param: :code, format: false do
          member do
            post :buy
            post :setup
            post :pay
          end
        end
        # The Account tab, and "Your children" as on hicoach.app/account/children (Api::V1::Student::ChildrenController).
        resource :account, only: :show, format: false
        # A student or parent closes their own account (Identity::CloseAccount).
        resource :account_closure, only: %i[show create], format: false
        # "Your card" as on hicoach.app/account/card (Api::V1::Student::CardsController): the screen, what
        # Airwallex's card screen needs to start, saving the card it checked, and paying what is owed.
        resource :card, only: %i[show create], format: false do
          post :setup
          post :pay
        end
        # "Payments" as on hicoach.app/account/payments (Student::PaymentHistory).
        get "payments", to: "payment_histories#show", format: false
        # Approving a payment with the bank, as on hicoach.app/account/pay/<lesson> and /account/pay/class/<place>
        # (Api::V1::Student::PaymentsController).
        scope "payments/:kind/:id", controller: "payments", constraints: { kind: /lessons|class_places/ } do
          get "", action: :show, format: false
          post "setup", action: :setup, format: false
          post "", action: :create, format: false
        end
        resources :children, only: %i[index create update destroy], format: false do
          member do
            post :parent_link
            delete "parents/:parent_id", action: :remove_parent
          end
        end
        # "Holidays" as on hicoach.app/account/holidays (Api::V1::Student::HolidaysController).
        resources :holidays, only: %i[index create update destroy], format: false do
          get :preview, on: :collection
          get :change_preview, on: :member
        end
        # Another time for a skipped week, as on hicoach.app/home/weeks/:id (Api::V1::Student::SkippedWeeksController).
        get "skipped_weeks/:id", to: "skipped_weeks#show", format: false
        post "skipped_weeks/:id", to: "skipped_weeks#create", format: false
        # "Google Calendar" as on hicoach.app/account/calendar (Api::V1::Student::CalendarsController).
        resource :calendar, only: %i[show destroy], format: false do
          post :connect
        end
        # Booking a coach by their address, as on hicoach.app/daniel-reyes (Api::V1::Student::BookingsController).
        resources :coaches, only: [], param: :slug, format: false do
          resource :booking, only: %i[show create], format: false do
            get :custom
            get :details
            post :place
          end
          # The coach's packages on offer, and picking one to buy, as on hicoach.app/daniel-reyes/packages
          # (Api::V1::Student::CoachPackagesController).
          resources :packages, only: :index, controller: "coach_packages", format: false do
            post :pick, on: :member
          end
          # Rating the coach, and every review of them that shows, as on hicoach.app/home/reviews/daniel-reyes and
          # hicoach.app/daniel-reyes/reviews (Api::V1::Student::ReviewsController).
          resource :review, only: %i[show update destroy], format: false
          resources :reviews, only: :index, format: false do
            post :report, on: :member
          end
          # Reporting the coach's profile to HiCoach (ProfileReports).
          resource :report, only: :create, format: false
          # Keeping the coach in "Your favourites", as the heart on hicoach.app does (Api::V1::Student::FavouritesController).
          resource :favourite, only: %i[update destroy], format: false
        end
      end
      namespace :coach do
        resource :profile, only: :create, format: false
        resource :setup, only: :show, format: false do
          post :invite_done
        end
        resource :settings, only: %i[show update], format: false
        resource :weekly_hours, only: %i[show update], format: false do
          delete "other_dates/:date", action: :use_usual, on: :collection
        end
        resource :media, only: :show, controller: "media", format: false do
          post :uploads
          put ":kind", action: :attach, as: :attach
          delete ":kind", action: :remove, as: :remove
        end
        resources :sports, only: %i[index create update destroy], format: false do
          get :price_change, on: :member
          put :class_rates, on: :member
        end
        resources :price_changes, only: %i[index destroy], format: false
        resources :packages, only: %i[index create update destroy], format: false do
          get :preview, on: :collection
        end
        # The coach's own promo codes (Api::V1::Coach::PromoCodesController); destroy stops one.
        resources :promo_codes, only: %i[index create destroy], format: false do
          get :preview, on: :collection
        end
        resource :price_advice, only: :show, controller: "price_advice", format: false
        resource :home, only: :show, format: false
        resource :wallet, only: :show, format: false
        resource :earnings_trend, only: :show, format: false
        resource :earnings, only: :show, controller: "earnings", format: false
        resource :stats, only: :show, controller: "stats", format: false
        resource :travel, only: %i[show create], controller: "travel", format: false
        resource :income_statement, only: :show, format: false do
          get :file
        end
        resource :students_away, only: :show, controller: "students_away", format: false
        # The reviews about the coach, and reporting one (spec, "Find a coach, 14 Dec 2026").
        resources :reviews, only: :index, format: false do
          post :report, on: :member
        end
        resources :withdrawals, only: %i[index create], format: false
        # The coach closes their own account (Identity::CloseAccount).
        resource :account_closure, only: %i[show create], format: false
        resource :bank_account, only: %i[show update], format: false
        # The pictures of the coach's ID (Coach::IdPictures).
        resource :id_check, only: %i[show update], format: false do
          post :files, action: :start_file
        end
        # The coach's Google Calendar: connecting, the calendars that block lesson times, disconnecting.
        resource :calendar, only: %i[show update destroy], format: false do
          post :connect
        end
        resource :schedule, only: :show, format: false
        resources :requests, only: :index, format: false do
          post :snooze, on: :collection
        end
        resource :briefing, only: :show, format: false
        resources :rain_notices, only: [], format: false do
          post :read, on: :member
        end
        resources :students, only: %i[index show], format: false do
          # The Students tab: every student with their lessons, earnings and credit.
          get :overview, on: :collection
          # A name typed in the student picker, in the body; the GET is for older apps, and with no name.
          post :search, on: :collection, action: :index
          # One student's page: more of their history, and the coach's private note about them.
          get :history, on: :member
          resource :note, only: :update, format: false, controller: "student_notes"
        end
        resources :conversations, only: %i[index create show], format: false do
          collection do
            get :unread
            get :people
            # The same with the name typed in the body; the GET is for older apps, and with no name.
            post :people
          end
          member do
            post :read
            post :report
            post :block
            delete :block, action: :unblock
          end
          resources :messages, only: :create, format: false, controller: "conversation_messages"
          post :lesson_card, to: "conversation_messages#lesson_card", format: false
        end
        resources :package_links, only: %i[create destroy], format: false
        resources :lesson_links, only: :create, format: false do
          get :check, on: :collection
          get :next_free, on: :collection
        end
        resources :group_classes, only: %i[index create show update], format: false do
          collection do
            get :defaults
            get :check
          end
          member do
            post :cancel
            post "late_cancels/:place_id", action: :late_cancel, as: :late_cancel
            post "no_show_reports/:place_id/agree", action: :agree_no_show, as: :agree_no_show
            post "no_show_reports/:place_id/decline", action: :decline_no_show, as: :decline_no_show
            # Disagreeing about one student's place, or answering the student who did, as for a lesson (23 Dec 2026).
            post "disagreements/:place_id", to: "class_disagreements#create", as: :disagreement
            post "disagreements/:place_id/files", to: "class_disagreements#start_file", as: :disagreement_files
            put "disagreements/:place_id/files", to: "class_disagreements#add_files"
            get "disagreements/:place_id/files/:file_id", to: "class_disagreements#file", as: :disagreement_file
            post "student_weather/:place_id/agree", action: :agree_weather, as: :agree_weather
            post "student_weather/:place_id/decline", action: :decline_weather, as: :decline_weather
            get :weather_options
            post :weather_report
            get :hiding
            put :hiding, action: :hide
            patch :words
            patch :terms
          end
        end
        resource :booking_page, only: %i[show update], format: false
        resources :invited_students, only: %i[index create destroy], format: false do
          post :sent, on: :member
        end
        resources :lessons, only: %i[index show create update], format: false do
          resource :reschedule_options, only: :show, format: false
          resource :week_options, only: :show, format: false
          post :place_charge, on: :member
          resources :reschedule_requests, only: :create, format: false, controller: "lesson_reschedule_requests"
          get :cancellation_preview, to: "cancellations#preview", format: false
          resource :cancellation, only: :create, format: false
          resource :weather_options, only: :show, format: false
          resource :weather_report, only: :create, format: false do
            # A student's weather report: the coach agrees or says no (spec, 10 Dec 2026).
            post :agree
            post :decline
          end
          # A student's report that the coach didn't show up (spec, 10 Dec 2026).
          resource :no_show_report, only: [], format: false do
            post :agree
            post :decline
          end
          # The coach records that the student didn't show up, or takes it back (21 Dec 2026).
          resource :student_no_show, only: %i[create destroy], format: false
          # Disagreeing about a lesson, or answering the student who did (spec, 11 Dec 2026).
          resource :disagreement, only: :create, format: false do
            # The photos and PDFs added to it: an upload link, adding them to words already sent, and opening one.
            post :files, action: :start_file
            put :files, action: :add_files
            get "files/:file_id", action: :file, as: :file
          end
          # A lesson whose card hold was lost close to it: the coach teaches it or calls it off (11 Dec 2026).
          resource :lost_hold, only: [], format: false do
            post :agree
            post :decline
          end
          resource :waiver, only: :create, format: false
        end
        resources :bookings, only: [], format: false do
          member do
            post :accept
            post :decline
          end
        end
        resources :reschedule_requests, only: [], format: false do
          member do
            post :accept
            post :decline
          end
        end
        resources :holidays, only: %i[index create update destroy], format: false do
          get :preview, on: :collection
          get :change_preview, on: :member
        end
        resources :student_holidays, only: %i[index create update destroy], format: false do
          get :preview, on: :collection
          get :change_preview, on: :member
        end
        resources :series, only: [], format: false do
          member do
            post :accept
            post :decline
          end
          resources :skipped_weeks, only: :create, format: false
        end
      end
    end
  end

  # The admin panel for HiCoach staff (app/controllers/admin). With ADMIN_HOST set (production:
  # admin.hicoach.app) it answers on that host only, at its root: admin.hicoach.app/chats. Without
  # it (staging, development, tests) it sits under /admin on the backend's own address.
  admin_scope = { module: :admin, as: :admin, format: false }
  admin_scope[:path] = "admin" if ENV["ADMIN_HOST"].blank?
  constraints(->(request) { ENV["ADMIN_HOST"].blank? || request.host == ENV["ADMIN_HOST"] }) do
    scope(**admin_scope) do
      root to: "chats#index"
      get "sign_in", to: "sessions#new", as: :sign_in
      post "sign_in/google", to: "sessions#google", as: :google_sign_in
      post "sign_in/rehearsal", to: "rehearsal#create", as: :rehearsal_sign_in
      delete "sign_in", to: "sessions#destroy"
      resources :staff, only: %i[index create destroy] do
        member do
          post :approver
          delete :approver, action: :not_approver
        end
      end
      resources :chats, only: %i[index show] do
        post "/", action: :search, on: :collection
        resources :messages, only: :create, controller: "chat_messages"
      end
      resources :chat_openings, only: :index
      resources :group_classes, only: :show do
        post :was_held, on: :member
      end
      get "response_times", to: "response_times#index", as: :response_times
      # What the last runs of the money jobs couldn't do (Admin::TimedWork).
      get "timed_work", to: "timed_work#index", as: :timed_work
      resources :chat_reports, only: [] do
        post :dealt_with, on: :member
      end
      # Coaches' profiles students and parents reported (Admin::ProfileReportsController).
      resources :profile_reports, only: :index do
        post :dealt_with, on: :member
      end
      # Reported reviews, and hiding or showing one again (Admin::ReviewsController).
      resources :reviews, only: :index do
        member do
          post :hide
          post :show_again
        end
      end
      resources :review_reports, only: [], controller: "reviews" do
        post :leave, on: :member
      end
      resources :coaches, only: %i[index show] do
        post "/", action: :search, on: :collection
        resource :verification, only: %i[create destroy], controller: "coach_verifications"
        resource :id_check, only: %i[show create destroy] do
          get "pictures/:picture_id", action: :picture, as: :picture
        end
        resources :penalty_points, only: %i[create destroy]
        resource :closed_day, only: :create, controller: "coach_days"
        delete "media/:kind", to: "coach_media#destroy", as: :media, constraints: { kind: /photo|video/ }
        resources :sports, only: :update, controller: "coach_sports"
        # Removing the coach, with students' unused package credit paid back (Admin::CoachRemovals).
        resource :removal, only: :create, controller: "coach_removals" do
          post "refunds/:refund_id/again", action: :refund_again, as: :refund_again
        end
      end
      # A payout's :id is its withdrawal's.
      resources :payouts, only: :index do
        collection do
          post :approve
          post :check
        end
        member do
          post :hold
          delete :hold, action: :release
          post :send_again
          post :dealt_with
        end
      end
      resources :sports, only: %i[index update] do
        member do
          post :merge
          get :compare
          post :keep
        end
      end
      # Find a coach's banners (Admin::BannersController).
      resources :banners, only: %i[index create destroy]
      # HiCoach's own promo codes (Admin::PromoCodesController); destroy stops one.
      resources :promo_codes, only: %i[index create destroy]
      # HiCoach's fee (Admin::FeesController); new is the page that asks staff to confirm, destroy cancels a change.
      resources :fees, only: %i[index new create destroy]
      # The oldest app version allowed, for iPhone and Android (Admin::AppVersionsController); :id is the platform.
      resources :app_versions, only: %i[index update] do
        member do
          put :notice, action: :write_notice
          delete :notice, action: :remove_notice
        end
      end
      resources :pauses, only: %i[index create destroy]
      # Whether packages renew by themselves (Admin::RenewalSwitchesController); destroy turns it off.
      resources :renewal_switches, only: %i[index create destroy]
      resources :students, only: %i[index show] do
        post "/", action: :search, on: :collection
        resource :booking_stop, only: %i[create destroy]
        # Opening it with the email of the student's second, empty account.
        resource :old_account, only: %i[create update destroy]
        # Don't ask for a parent at the next sign-in: the old app's birth date was wrong.
        delete :parent_question, on: :member
        post :open_as, on: :member, to: "rehearsal#open_as"
      end
      # Switching a whole account off and on again, from a coach's or a student's page.
      resources :accounts, only: [] do
        resource :switch, only: %i[create destroy], controller: "account_switches" do
          post :sign_out
          # HiCoach pays the coach for a lesson the switched-off account isn't charged for.
          post :cover
          post :name
        end
        # Staff take a parent off a child (P53).
        resources :children, only: [] do
          resource :parent_removal, only: :create, controller: "parent_removals"
        end
        # The copy of their data somebody asked for.
        resource :data_copy, only: :create
      end
      resources :credit_batches, only: [] do
        resource :extension, only: :create, controller: "credit_extensions"
      end
      resources :lessons, only: %i[index show] do
        post "/", action: :search, on: :collection
        resource :change, only: %i[new create], controller: "lesson_changes"
        # A refused form asked for again at its own address, as with disagreements below.
        get :change, to: "lesson_changes#form_page", as: nil
        # A lesson's money back after the time to report it is over (Admin::LessonGiveBacksController).
        resource :give_back, only: :create, controller: "lesson_give_backs"
      end
      # Place search for changing a lesson's place (a POST: what was typed stays out of the address).
      post "places", to: "places#create", as: :places
      resources :unpaid_lessons, only: :index do
        member do
          post :cover
          post :paid
        end
      end
      # Money taken from a card that paid for nothing, listed on the Unpaid page.
      resources :old_app_refunds, only: %i[create destroy]
      resources :left_over_payments, only: [] do
        post :settle, on: :member
        post :refund_again, on: :member
      end
      resources :disputes, only: :index do
        # A disputed lesson's, class place's or package's evidence in one page (Admin::DisputeEvidence).
        get :evidence, on: :member
        # The refund of an enquiry HiCoach accepted, made in Airwallex's web app.
        get :refunds, on: :member
        post :record_refund, on: :member
        post :no_refund, on: :member
        # An enquiry of the bank that Airwallex never says the end of.
        post :end_enquiry, on: :member
      end
      # The dispute log: lessons a student or coach disagrees about.
      resources :class_weather_answers, only: :create
      resources :disagreements, only: :index do
        member do
          post :decide
          post :make_up
          post :refund_again
          # A refused form stands at its own address. Asked for again there (signing in, a press on something gone), the page opens.
          %i[decide make_up].each { |refused| get refused, action: :form_page, as: nil }
        end
        get "files/:file_id", on: :collection, action: :file, as: :file
        post "months/:refund_id/refund_again", on: :collection, action: :month_refund_again, as: :month_refund_again
        post "places/:refund_id/refund_again", on: :collection, action: :place_refund_again, as: :place_refund_again
        post "refunds/:refund_id/by_hand", on: :collection, action: :by_hand, as: :refund_by_hand
      end
    end
  end

  # Airwallex's messages to HiCoach (webhooks): app/controllers/webhooks.
  post "webhooks/airwallex", to: "webhooks/airwallex#create", format: false

  # The live server also answers on admin.hicoach.app and api.hicoach.app (ADMIN_HOST, above). The student pages are
  # on hicoach.app alone: anything else asked of the panel's host goes to the panel's start, and a page asked of the
  # API's host to the same page on hicoach.app.
  if ENV["ADMIN_HOST"].present?
    elsewhere = lambda do |request|
      request.host != URI(WebAddress.base).host && !request.path.start_with?("/api/", "/rails/")
    end
    match "(*page)", via: :all, format: false, constraints: elsewhere, to: redirect(status: 302) { |_, request|
      request.host == ENV["ADMIN_HOST"] ? "/" : "#{WebAddress.base}#{request.fullpath}"
    }
  end

  # What Cloud Shell opens first, on the site with the old app's data copy only.
  root to: redirect("/admin", status: 302), constraints: ->(_request) { RehearsalSite.on? }

  # The pages students open in a browser (app/controllers/web): lesson links, group class links and signing in.
  scope module: :web, format: false do
    # Where Google sends someone back after connecting their calendar: a coach goes on to the coach
    # app, a student to their Google Calendar page.
    get "calendar/google/return", to: "google_calendars#finish"
    # The page that opens the phone app again, for a coach who started there.
    get "calendar/google/phone", to: "google_calendars#phone"
    # "Add to calendar" on a lesson or a group class: its calendar file (LessonCalendarFile).
    get "calendar/lesson", to: "lesson_calendar_files#show", kind: "lesson"
    get "calendar/class", to: "lesson_calendar_files#show", kind: "class"
    get "l/:code", to: "lesson_links#show", as: :lesson_link_page
    post "l/:code/confirm", to: "lesson_links#confirm", as: :confirm_lesson_link_page
    get "l/:code/decline", to: "lesson_links#decline_sheet"
    post "l/:code/decline", to: "lesson_links#decline"
    post "l/:code/place", to: "lesson_links#place"
    # Place search for a place the student chooses (a POST: what was typed stays out of the address).
    post "account/places", to: "places#index"
    # A package the coach sent: the page, buying with the saved card, and the bank's approval form.
    get "p/:code", to: "package_links#show", as: :package_link_page
    post "p/:code/promo", to: "package_links#promo"
    post "p/:code/card", to: "package_links#card"
    post "p/:code/buy", to: "package_links#buy"
    post "p/:code/setup", to: "package_links#setup"
    post "p/:code/paynow", to: "package_links#paynow"
    post "p/:code/pay", to: "package_links#pay"
    get "g/:code", to: "group_classes#show", as: :group_class_page
    post "g/:code/join", to: "group_classes#join", as: :join_group_class_page
    post "g/:code/leave", to: "group_classes#leave", as: :leave_group_class_page
    post "g/:code/wait", to: "group_classes#wait", as: :wait_for_group_class_page
    post "g/:code/wait_way", to: "group_classes#wait_way", as: :wait_way_for_group_class_page
    post "g/:code/stop_waiting", to: "group_classes#stop_waiting", as: :stop_waiting_for_group_class_page
    post "auth/password", to: "sessions#create"
    post "auth/google", to: "sessions#google"
    post "auth/apple", to: "sessions#apple"
    get "auth/apple", to: "sessions#apple_return"
    delete "auth", to: "sessions#destroy"
    # Forgotten password: ask for a code by email, then type it in with a new password.
    get "auth/forgot", to: "password_resets#new", as: :forgot_password_page
    post "auth/forgot", to: "password_resets#create"
    get "auth/reset", to: "password_resets#edit", as: :reset_password_page
    post "auth/reset", to: "password_resets#finish"
    # A Google or Apple sign-in for a moved account under another email: email a code, then type it in.
    post "auth/code", to: "sign_in_codes#create"
    get "auth/confirm", to: "sign_in_codes#edit", as: :sign_in_code_page
    post "auth/confirm", to: "sign_in_codes#finish"
    delete "auth/confirm", to: "sign_in_codes#destroy"
    post "account/whatsapp_number", to: "accounts#whatsapp_number"
    # The number changed later, from Account's WhatsApp row.
    get "account/whatsapp", to: "accounts#edit_whatsapp"
    post "account/whatsapp", to: "accounts#update_whatsapp"
    # "Your name": asked of a login moved without one, and changed later from Account.
    get "account/name", to: "accounts#edit_name"
    post "account/name", to: "accounts#name"
    post "account/parent", to: "parent_takeovers#finish"
    post "account/parent/code", to: "parent_takeovers#create"
    delete "account/parent/code", to: "parent_takeovers#destroy"
    get "account/password", to: "passwords#edit", as: :change_password_page
    post "account/password", to: "passwords#update"
    # The code from the email of the student's first account (Admin::OldAccounts).
    get "account/earlier", to: "old_accounts#edit", as: :old_account_page
    post "account/earlier", to: "old_accounts#finish"
    post "account/earlier/code", to: "old_accounts#create"
    # The link at the foot of a reminder email: stop the reminders, or turn them back on.
    get "emails/stop/:token", to: "emails#show", as: :stop_emails_page
    post "emails/stop/:token", to: "emails#stop"
    post "emails/stop/:token/undo", to: "emails#start"
    # "Your children" (spec, "Parents and children", 9 Dec 2026).
    get "account/children", to: "children#index", as: :children_page
    post "account/children", to: "children#create"
    post "account/children/:id", to: "children#update"
    post "account/children/:id/remove", to: "children#remove"
    # "Add another parent": the link a parent makes, and its own page.
    post "account/children/:id/parent_link", to: "children#parent_link"
    post "account/children/:id/parents/:parent_id/remove", to: "children#remove_parent"
    # "Holidays": the student sets the dates they are away (spec, "Student holidays", 9 Dec 2026).
    # "Google Calendar": a student or parent connects theirs (Joshua, 10 Dec 2026).
    get "account/calendar", to: "calendars#show", as: :student_calendar_page
    post "account/calendar/connect", to: "calendars#connect"
    post "account/calendar/disconnect", to: "calendars#disconnect"
    post "account/calendar/turn_off", to: "calendars#turn_off"
    get "account/holidays", to: "holidays#index", as: :holidays_page
    get "account/holidays/review", to: "holidays#review"
    post "account/holidays", to: "holidays#create"
    get "account/holidays/:id/remove", to: "holidays#remove_review"
    post "account/holidays/:id/remove", to: "holidays#remove"
    get "account/holidays/:id/change", to: "holidays#change_review"
    post "account/holidays/:id/change", to: "holidays#change"
    get "parent/:code", to: "parent_links#show"
    post "parent/:code/join", to: "parent_links#join"
    # Find a coach (spec, "Find a coach, 14 Dec 2026"), open signed out; before the booking page's :slug.
    get "explore", to: "explore#show", as: :explore_page
    # The student's home and a lesson's own page (spec, "Student side, 8 Dec 2026").
    get "home", to: "home#show", as: :student_home_page
    # The other three tabs, as in the app (Joshua, 12 Dec 2026). Lessons' history stays at home/history.
    get "lessons", to: "home#lessons", as: :student_lessons_page
    get "messages", to: "home#messages", as: :student_messages_page
    get "account", to: "home#account", as: :student_account_page
    get "home/history", to: "home#history", as: :student_history_page
    get "home/lessons/:id", to: "home#lesson", as: :student_lesson_page
    get "home/lessons/:id/cancel", to: "home#cancel", as: :student_cancel_page
    post "home/lessons/:id/cancel", to: "home#cancel_lesson"
    post "home/lessons/:id/requests/:request_id/accept", to: "lesson_requests#accept"
    post "home/lessons/:id/requests/:request_id/decline", to: "lesson_requests#decline"
    get "home/lessons/:id/move", to: "lesson_moves#show", as: :student_move_page
    post "home/lessons/:id/move", to: "lesson_moves#create"
    post "home/lessons/:id/requests/:request_id/take_back", to: "lesson_moves#take_back"
    post "home/lessons/:id/take_back", to: "home#take_back"
    get "home/lessons/:id/weather", to: "weather_reports#show", as: :student_weather_page
    post "home/lessons/:id/weather", to: "weather_reports#create"
    get "home/lessons/:id/no-show", to: "no_shows#show", as: :student_no_show_page
    post "home/lessons/:id/no-show", to: "no_shows#create"
    post "home/lessons/:id/no-show/take_back", to: "no_shows#take_back"
    # The same for one student's place in a group class, by the place's id.
    get "home/classes/:id/weather", to: "class_weather_reports#show", as: :student_class_weather_page
    post "home/classes/:id/weather", to: "class_weather_reports#create"
    get "home/classes/:id/no-show", to: "class_no_shows#show", as: :student_class_no_show_page
    post "home/classes/:id/no-show", to: "class_no_shows#create"
    post "home/classes/:id/no-show/take_back", to: "class_no_shows#take_back"
    get "home/classes/:id/disagree", to: "class_disagreements#show", as: :student_class_disagree_page
    post "home/classes/:id/disagree", to: "class_disagreements#create"
    get "home/classes/:id/disagree/files", to: "class_disagreements#files"
    put "home/classes/:id/disagree/files", to: "class_disagreements#add_files"
    post "home/classes/:id/disagree/files", to: "class_disagreements#start_file"
    get "home/classes/:id/disagree/files/:file_id", to: "class_disagreements#file"
    get "home/lessons/:id/disagree", to: "disagreements#show", as: :student_disagree_page
    post "home/lessons/:id/disagree", to: "disagreements#create"
    get "home/lessons/:id/disagree/files", to: "disagreements#files", as: :student_disagree_files_page
    put "home/lessons/:id/disagree/files", to: "disagreements#add_files"
    post "home/lessons/:id/disagree/files", to: "disagreements#start_file"
    get "home/lessons/:id/disagree/files/:file_id", to: "disagreements#file", as: :student_disagree_file
    # Another time for a skipped week (spec, "Picking another time for a skipped week", 9 Dec 2026).
    get "home/weeks/:id", to: "skipped_weeks#show", as: :skipped_week_page
    post "home/weeks/:id", to: "skipped_weeks#create"
    get "home/requests/:id", to: "home#weekly_request", as: :student_weekly_request_page
    post "home/requests/:id/take_back", to: "home#take_back_weekly"
    # Rating a coach (spec, "Find a coach, 14 Dec 2026"): the form, saving it, deleting it.
    scope "home/reviews/:slug", constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ } do
      get "", to: "reviews#show", as: :review_page
      post "", to: "reviews#save"
      patch "", to: "reviews#save"
      delete "", to: "reviews#destroy"
    end
    # Turning a package's auto-renew off or on (Packages::Renew).
    post "account/packages/:id/auto_renew_off", to: "package_renewals#off"
    post "account/packages/:id/auto_renew_on", to: "package_renewals#on"
    # A student or parent closes their own account (Identity::CloseAccount).
    get "account/close", to: "account_closures#show"
    # "Sign out on all phones" (Identity::SignOutEverywhere).
    get "account/sign_out_everywhere", to: "sign_outs#show"
    post "account/sign_out_everywhere", to: "sign_outs#create"
    post "account/close", to: "account_closures#create"
    # The card a student or parent pays with (only while payments are on).
    get "account/card", to: "cards#show", as: :card_page
    # What the login paid and what came back, by the day (Student::PaymentHistory).
    get "account/payments", to: "home#payments", as: :student_payments_page
    post "account/card/setup", to: "cards#setup"
    post "account/card", to: "cards#create"
    post "account/card/pay", to: "cards#pay"
    # Paying for a lesson while the student is there, so their bank can approve it (3-D Secure).
    get "account/pay/:lesson_id", to: "payments#show", as: :payment_page
    post "account/pay/:lesson_id/setup", to: "payments#setup"
    post "account/pay/:lesson_id", to: "payments#create"
    # The same for a student's place in a group class.
    get "account/pay/class/:place_id", to: "payments#show", as: :class_payment_page
    post "account/pay/class/:place_id/setup", to: "payments#setup"
    post "account/pay/class/:place_id", to: "payments#create"
    # The same for a month of a weekly class.
    get "account/pay/month/:month_id", to: "payments#show", as: :month_payment_page
    post "account/pay/month/:month_id/setup", to: "payments#setup"
    post "account/pay/month/:month_id", to: "payments#create"

    # The student's chat with a coach, hicoach.app/chat/daniel-reyes.
    scope "chat/:slug", constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ } do
      get "", to: "chats#show", as: :chat_page
      get "messages", to: "chats#messages"
      post "messages", to: "chats#create"
      post "report", to: "chats#report"
      post "block", to: "chats#block"
      delete "block", to: "chats#unblock"
      post "live_ticket", to: "chats#live_ticket"
    end
  end

  # An address of one word typed with capitals (hicoach.app/Daniel-Reyes, on a name card): the same in small letters.
  get ":slug", to: redirect { |params, request| [ "/#{params[:slug].downcase}", request.query_string.presence ].compact.join("?") },
               format: false, constraints: { slug: /[A-Za-z0-9-]*[A-Z][A-Za-z0-9-]*/ }
  # A coach's booking page, hicoach.app/daniel-reyes; last, so every other address wins.
  get ":slug", to: "web/booking_pages#show", format: false, constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ }, as: :booking_page
  get ":slug/book", to: "web/booking_pages#book", format: false, constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ }
  post ":slug/book", to: "web/booking_pages#create", format: false, constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ }
  post ":slug/place", to: "web/booking_pages#place", format: false, constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ }
  get ":slug/custom", to: "web/booking_pages#custom", format: false, constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ }
  post ":slug/custom", to: "web/booking_pages#keep", format: false, constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ }
  get ":slug/custom/check", to: "web/booking_pages#check", format: false, constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ }
  get ":slug/times", to: "web/booking_pages#times", format: false, constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ }
  get ":slug/money", to: "web/booking_pages#money", format: false, constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ }
  # Every review of the coach that shows (spec, "Find a coach, 14 Dec 2026").
  get ":slug/reviews", to: "web/booking_pages#reviews", format: false, constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ }
  # Reporting the coach's profile, or one review of them (?review=), to HiCoach (Web::ReportsController).
  get ":slug/report", to: "web/reports#show", format: false, constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ }
  post ":slug/report", to: "web/reports#create", format: false, constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ }
  # The coach's packages on offer, and picking one, which opens its package link page (PackageLinks::Offered).
  get ":slug/packages", to: "web/booking_pages#packages", format: false, constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ }
  post ":slug/packages/:id", to: "web/booking_pages#package", format: false, constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ }
  # The heart: keeping the coach in "Your favourites", and the sign-in it opens signed out (Web::FavouritesController).
  get ":slug/favourite", to: "web/favourites#show", format: false, constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ }
  post ":slug/favourite", to: "web/favourites#create", format: false, constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ }
  delete ":slug/favourite", to: "web/favourites#destroy", format: false, constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ }
end
