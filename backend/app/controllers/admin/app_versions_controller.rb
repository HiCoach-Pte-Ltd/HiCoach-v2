module Admin
  # The oldest version of the app HiCoach still supports, for iPhone and for Android (AppVersion). A phone
  # with an older one sees "Update HiCoach" and nothing else until it updates.
  class AppVersionsController < BaseController
    # GET /app_versions
    def index
      set = OldestAppVersion.includes(:changed_by).index_by(&:platform)
      @platforms = ::AppVersion::STORES.map do |platform, store|
        { platform: platform, phones: store[:phones], oldest: set[platform],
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
  end
end
