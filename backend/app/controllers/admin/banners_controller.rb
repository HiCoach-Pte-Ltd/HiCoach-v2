module Admin
  # Find a coach's banners (spec, "Find a coach, 14 Dec 2026", choice 13): put one up with its image, the words for
  # screen readers, an optional page on hicoach.app and its days, or take one down, which for a past one is deleting it (Banners).
  class BannersController < BaseController
    helper_method :shows

    # GET /banners: those still to come or showing, then the past ones.
    def index
      now = Time.current
      @today = now.in_time_zone("Asia/Singapore").to_date
      @live_id = ::Explore::Banner.live(now)&.id
      @current, @past = Banner.order(starts_on: :desc, created_at: :desc).partition { _1.ends_on >= @today }
    end

    # POST /banners {image, alt_text, link, starts_on, ends_on, press}
    def create
      ::Banners.create!(image: params[:image], alt_text: params[:alt_text], link: params[:link],
                        starts_on: params[:starts_on], ends_on: params[:ends_on], staff: current_staff, press: text_param(:press))
      redirect_to admin_banners_path, notice: "The banner is saved."
    rescue Refused => e
      show_again(e.message, field: e.field)
    end

    # DELETE /banners/:id
    def destroy
      banner = Banner.find(params[:id])
      ::Banners.remove!(banner)
      past = banner.ends_on < Time.current.in_time_zone("Asia/Singapore").to_date
      keep_action("#{past ? 'Deleted the past' : 'Took down the'} banner \"#{banner.alt_text}\"")
      redirect_to admin_banners_path, notice: past ? "The banner is deleted." : "The banner is taken down."
    end

    private

    # Whether the banner is on Find a coach now, and if not, why.
    def shows(banner)
      return "Showing now" if banner.id == @live_id
      return "From #{banner.starts_on.strftime('%a %-d %b %Y')}" if banner.starts_on > @today

      "Not shown: a banner with a later first day is showing"
    end
  end
end
