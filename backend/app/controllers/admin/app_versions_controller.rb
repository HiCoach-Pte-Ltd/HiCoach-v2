module Admin
  # The oldest version of the app HiCoach still supports, for iPhone and for Android (AppVersion). A phone
  # with an older one sees "Update HiCoach" and nothing else until it updates.
  class AppVersionsController < BaseController
    # GET /app_versions
    def index
      set = OldestAppVersion.includes(:changed_by).index_by(&:platform)
      notices = AppNotice.includes(:written_by).index_by(&:platform)
      @platforms = ::AppVersion::STORES.map do |platform, store|
        { platform: platform, phones: store[:phones], oldest: set[platform], notice: notices[platform],
          in_use: ::AppVersion.in_use(platform).sort.reverse }
      end
    end

    # PATCH /app_versions/:id {version}; :id is ios or android
    def update
      phones = ::AppVersion::STORES.dig(params[:id], :phones)
      version = text_param(:version).to_s.strip
      was = ::AppVersion.oldest(params[:id]).to_s
      ::AppVersion.set(platform: params[:id], version: version, by: current_staff)
      if version != was
        keep_action("#{phones}: oldest version allowed changed from #{was.presence || 'none'} to #{version.presence || 'none'}")
      end
      redirect_to admin_app_versions_path,
                  notice: version.empty? ? "#{phones} on every version can use HiCoach." : "#{phones} need HiCoach #{version} or newer."
    rescue Refused => e
      redirect_to admin_app_versions_path, alert: e.message
    end

    # PUT /app_versions/:id/notice {words, to_version}: the line on top of every screen of the app
    def write_notice
      phones = ::AppVersion::STORES.dig(params[:id], :phones)
      ::AppVersion.write_notice(platform: params[:id], words: text_param(:words), to_version: text_param(:to_version), by: current_staff)
      notice = AppNotice.find_by!(platform: params[:id])
      keep_action("Put a line in the app on #{phones}#{" up to #{notice.to_version}" if notice.to_version}: #{notice.words}")
      redirect_to admin_app_versions_path, notice: "The line is up for #{phones}. Each shows it the next time HiCoach is opened."
    rescue Refused => e
      redirect_to admin_app_versions_path, alert: e.message
    end

    # DELETE /app_versions/:id/notice
    def remove_notice
      notice = AppNotice.find_by(platform: params[:id])
      if notice&.destroy
        keep_action("Took down the line in the app on #{::AppVersion::STORES.dig(params[:id], :phones)}: #{notice.words}")
      end
      redirect_to admin_app_versions_path, notice: "The line is down. An open app drops it the next time it comes back to the front."
    end
  end
end
