module Admin
  # The oldest version of the app HiCoach still supports, for iPhone and for Android (AppVersion). A phone
  # with an older one sees "Update HiCoach" and nothing else until it updates.
  # Each form sends what its page showed (seen): a colleague's change since is never overwritten unseen.
  class AppVersionsController < BaseController
    helper_method :seen

    # GET /app_versions
    def index
      set = OldestAppVersion.includes(:changed_by).index_by(&:platform)
      notices = AppNotice.includes(:written_by).index_by(&:platform)
      @platforms = ::AppVersion::STORES.map do |platform, store|
        { platform: platform, phones: store[:phones], oldest: set[platform], notice: notices[platform],
          in_use: ::AppVersion.in_use(platform).sort.reverse }
      end
    end

    # PATCH /app_versions/:id {version, seen}; :id is ios or android
    def update
      phones = ::AppVersion::STORES.dig(params[:id], :phones)
      version = text_param(:version).to_s.strip
      action = "#{phones}: oldest version allowed changed from "
      OldestAppVersion.transaction do
        now = OldestAppVersion.lock.find_by(platform: params[:id])
        was = now&.version.to_s
        if version != was
          refuse_unseen(now, by: now&.changed_by, action: action, says: now ? "The oldest version allowed is now #{was}." : "Every version is allowed now.")
        end
        ::AppVersion.set(platform: params[:id], version: version, by: current_staff)
        keep_action("#{action}#{was.presence || 'none'} to #{version.presence || 'none'}") if version != was
      end
      redirect_to admin_app_versions_path,
                  notice: version.empty? ? "#{phones} on every version can use HiCoach." : "#{phones} need HiCoach #{version} or newer."
    rescue Refused => e
      redirect_to admin_app_versions_path, alert: e.message
    end

    # PUT /app_versions/:id/notice {words, to_version, seen}: the line on top of every screen of the app
    def write_notice
      phones = ::AppVersion::STORES.dig(params[:id], :phones)
      AppNotice.transaction do
        refuse_unseen_line(phones)
        ::AppVersion.write_notice(platform: params[:id], words: text_param(:words), to_version: text_param(:to_version), by: current_staff)
        notice = AppNotice.find_by!(platform: params[:id])
        keep_action("Put a line in the app on #{phones}#{" up to #{notice.to_version}" if notice.to_version}: #{notice.words}")
      end
      redirect_to admin_app_versions_path, notice: "The line is up for #{phones}. Each shows it the next time HiCoach is opened."
    rescue Refused => e
      redirect_to admin_app_versions_path, alert: e.message
    end

    # DELETE /app_versions/:id/notice {seen}
    def remove_notice
      phones = ::AppVersion::STORES.dig(params[:id], :phones)
      AppNotice.transaction do
        if (notice = AppNotice.lock.find_by(platform: params[:id]))
          refuse_unseen_line(phones)
          notice.destroy!
          keep_action("#{TOOK_DOWN} #{phones}: #{notice.words}")
        end
      end
      redirect_to admin_app_versions_path, notice: "The line is down. An open app drops it the next time it comes back to the front."
    rescue Refused => e
      redirect_to admin_app_versions_path, alert: e.message
    end

    private

    TOOK_DOWN = "Took down the line in the app on".freeze
    private_constant :TOOK_DOWN

    # What a form's page showed: the row as it was then, or that there was none.
    def seen(row) = row ? row.updated_at.utc.iso8601(6) : "none"

    def refuse_unseen_line(phones)
      now = AppNotice.lock.find_by(platform: params[:id])
      refuse_unseen(now, by: now&.written_by, action: "#{TOOK_DOWN} #{phones}:", says: now ? "The line up now: #{now.words}" : "No line is up now.")
    end

    # Who changed it and when is on the row, or in what staff did (StaffAction) once the row is gone.
    def refuse_unseen(now, by:, action:, says:)
      return if !params.key?(:seen) || params[:seen] == seen(now)

      at = now&.updated_at
      unless now
        last = StaffAction.where("words LIKE ?", "#{action}%").order(:created_at).last
        by, at = last&.staff, last&.created_at
      end
      raise Refused, "Nothing was changed: #{by ? "#{by.name} changed this on #{sg_time(at)}" : "this was changed"}, after your page was opened. #{says}"
    end
  end
end
