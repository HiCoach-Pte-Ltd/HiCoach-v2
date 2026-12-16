# Pin npm packages by running ./bin/importmap

pin "application"
# Find a coach on hicoach.app (web/explore): Stimulus and its two controllers, without Turbo.
pin "explore"
pin "@hotwired/turbo-rails", to: "turbo.min.js"
pin "@hotwired/stimulus", to: "stimulus.min.js"
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
pin_all_from "app/javascript/controllers", under: "controllers"
