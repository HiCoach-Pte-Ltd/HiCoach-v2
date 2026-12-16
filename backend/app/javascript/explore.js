// Find a coach (web/explore/show). Only Stimulus and the page's two controllers: the student pages run
// without Turbo, so a link or a form loads its page as it always has. With JavaScript off the page is a
// plain form and a "Show more coaches" link.
import { Application } from "@hotwired/stimulus"
import ExploreFiltersController from "controllers/explore_filters_controller"
import MoreCoachesController from "controllers/more_coaches_controller"

const application = Application.start()
application.register("explore-filters", ExploreFiltersController)
application.register("more-coaches", MoreCoachesController)
