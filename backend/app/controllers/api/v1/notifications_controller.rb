module Api
  module V1
    # The list of notices and the bell's number on Home, in both apps (slice 8, piece 12; NoticeList).
    # One list for the login, both sides together: each notice says which side it is for.
    class NotificationsController < BaseController
      before_action :authenticate_user!

      # GET /api/v1/notifications?page=1
      def index
        render json: NoticeList.new(current_user, page: params[:page], now: Time.current).call
      end

      # GET /api/v1/notifications/unread: the bell's number, and the mark that tells a student's app in a browser,
      # which asks for this every minute, to read its open screens again.
      def unread
        # First: a notice that comes before the count then changes the next answer's mark.
        news_mark = NoticeList.mark(current_user)
        render json: unread_total.merge(news_mark: news_mark)
      end

      # POST /api/v1/notifications/:id/read: a row was opened.
      def read
        return render_error(:not_found, "not_found", "That notification isn't in your list.") unless NoticeList.read(current_user, params[:id])

        render json: unread_total
      end

      private

      def unread_total = { unread: NoticeList.unread(current_user) }
    end
  end
end
