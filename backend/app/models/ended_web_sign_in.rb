# The sign-ins of a browser, to hicoach.app or the admin panel, that ended by signing out. The sign-in itself is in the
# browser's cookie, under an id of its own that Rails gives each new session; the server remembers which have ended,
# and refuses them from then on.
#
# Only signing out needs a row. A new password, an account that is switched off or closed, and somebody taken off the
# staff list end every sign-in at once, by what the cookie says about the account (Web::BaseController#current_user).
class EndedWebSignIn < ApplicationRecord
  # The person a session is signed in as; nil once it has ended. One query for both.
  def self.person(user_id, session)
    User.where.not(id: where(sign_in: mark(session)).select(:user_id)).find_by(id: user_id)
  end

  # Call it before the session is reset, which gives it a new id. Nothing when nobody is signed in.
  def self.add(session)
    user_id = session[:user_id] || session[:staff_user_id]
    insert({ user_id: user_id, sign_in: mark(session), created_at: Time.current }, unique_by: :sign_in) if user_id
  end

  # Every day, with the app's sign-ins (AllowlistedJwt.sweep): those of an account that has since ended all of its
  # sign-ins, or is closed, which stay refused without a row. The others are kept, as the cookie has no last day.
  def self.sweep
    where(<<~SQL).delete_all
      EXISTS (SELECT 1 FROM users WHERE users.id = ended_web_sign_ins.user_id
              AND (users.sign_ins_ended_at > ended_web_sign_ins.created_at OR users.closed_at IS NOT NULL))
    SQL
  end

  # The session's id as a digest, so that nothing here opens a sign-in.
  def self.mark(session) = session.id.private_id
  private_class_method :mark
end
