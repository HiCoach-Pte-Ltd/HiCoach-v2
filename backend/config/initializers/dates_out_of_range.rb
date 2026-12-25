# A date the database can't hold, such as "+99999999-01-01" typed by hand into an address, is a bad request and not a
# fault of HiCoach's. Here for every page and the app's API at once: each reads dates in its own place.
ActiveSupport.on_load(:action_controller) do
  rescue_from "PG::DatetimeFieldOverflow", "PG::InvalidDatetimeFormat" do |error|
    raise ActionController::BadRequest, error.message.lines.first
  end
end
