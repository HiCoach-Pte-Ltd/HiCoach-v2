module Admin
  # HiCoach's list of sports: rename one, or merge one into another (Admin::Sports).
  class SportsController < BaseController
    # GET /sports
    def index
      @sports = Sport.order(Arel.sql("lower(name)")).to_a
      @coach_counts = CoachSport.group(:sport_id).count
    end

    # PATCH /sports/:id {name}
    def update
      sport = Sport.find(params[:id])
      old = sport.name
      Sports.new.rename!(sport, text_param(:name))
      keep_action("Renamed the sport #{old} to #{sport.name}") if sport.name != old
      redirect_to admin_sports_path, notice: "#{old} is now #{sport.name}."
    rescue Refused => e
      redirect_to admin_sports_path, **refusal(e)
    end

    # POST /sports/:id/merge {into_id}
    def merge
      from = Sport.find(params[:id])
      into = Sport.find_by(id: params[:into_id].to_s)
      raise Refused.new("Pick the sport to merge #{from.name} into.", field: :into_id) unless into

      Sports.new.merge!(from, into)
      keep_action("Merged the sport #{from.name} into #{into.name}")
      redirect_to admin_sports_path, notice: "#{from.name} is merged into #{into.name}."
    rescue Sports::TeachBoth => e
      redirect_to compare_admin_sport_path(from, with: into.id), **refusal(e)
    rescue Refused => e
      redirect_to admin_sports_path, **refusal(e)
    end

    # GET /sports/:id/compare?with=: the coaches who teach both sports, each with their two listings
    # side by side, so staff can choose which each keeps (Joshua, 9 Dec 2026).
    def compare
      @from = Sport.find(params[:id])
      @into = Sport.find_by(id: params[:with].to_s)
      return redirect_to admin_sports_path, alert: "Pick the sport to compare #{@from.name} with." unless @into && @into.id != @from.id

      now = Time.current
      @rows = ListingComparison.coaches_teaching_both(@from, @into).filter_map do |coach|
        sides = ListingComparison.new(coach, now: now).call(@from, @into)
        [ coach, sides ] if sides
      end
    end

    # POST /sports/:id/keep {coach_id, drop_id}: the coach keeps their listing for this sport; the one
    # for drop_id is removed and what hangs on it moves here.
    def keep
      keep = Sport.find(params[:id])
      drop = Sport.find(params[:drop_id])
      coach = CoachProfile.includes(:user).find(params[:coach_id])
      Sports.new.keep_one!(coach, keep: keep, drop: drop)
      keep_action("Kept the #{keep.name} listing and removed the #{drop.name} one", coach: coach)
      redirect_to compare_admin_sport_path(params[:from_id].presence || drop.id, with: params[:into_id].presence || keep.id),
                  notice: "#{coach.user.name} keeps #{keep.name}. Their #{drop.name} listing is removed, and its lessons are now #{keep.name}."
    rescue Refused => e
      redirect_to admin_sports_path, **refusal(e)
    end
  end
end
