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
      Sports.new.rename!(sport, params[:name])
      redirect_to admin_sports_path, notice: "#{old} is now #{sport.name}."
    rescue Refused => e
      redirect_to admin_sports_path, alert: e.message
    end

    # POST /sports/:id/merge {into_id}
    def merge
      from = Sport.find(params[:id])
      into = Sport.find_by(id: params[:into_id].to_s)
      raise Refused, "Pick the sport to merge #{from.name} into." unless into

      Sports.new.merge!(from, into)
      redirect_to admin_sports_path, notice: "#{from.name} is merged into #{into.name}."
    rescue Refused => e
      redirect_to admin_sports_path, alert: e.message
    end
  end
end
