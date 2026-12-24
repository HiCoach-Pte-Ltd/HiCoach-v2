module Identity
  # Ends a person's Sign in with Apple at Apple when they close their account, so HiCoach leaves the list of apps on
  # their Apple Account. Apple asks this of an app with Sign in with Apple that lets people delete their account.
  #
  # Off unless APPLE_TEAM_ID, APPLE_SIGN_IN_KEY_ID and APPLE_SIGN_IN_KEY are set (docs/deploy/joshua-steps.md, P):
  # then nothing is asked of Apple, nothing is kept, and an account closes as it did before.
  #
  # Apple takes back a token, not a person. So each sign-in with Apple also sends the one-time code Apple gave with
  # it, which HiCoach trades for a token and keeps (keep, in AppleLinkJob). A person who last signed in before the
  # key was set, or in an app version that sends no code, has none until they sign in again.
  module AppleLinks
    # Apple couldn't be reached, or refused the request.
    class Unavailable < StandardError; end

    class << self
      attr_writer :client
    end

    # Tests put a stand-in in its place (test/support/apple_stand_in.rb).
    def self.client
      return @client if defined?(@client)

      @client = AppleClient.from_env
    end

    def self.on? = !client.nil?

    # After a sign-in with Apple. claims: AppleToken.verify's, whose client_id is the client Apple named. code: the
    # one-time code beside the token. redirect_uri: the return address the sign-in named; nil on an iPhone.
    # Nothing here can stop the sign-in.
    def self.keep_soon(user, claims, code:, redirect_uri:)
      return unless on? && claims[:client_id].present? && code.is_a?(String) && code.present?

      AppleLinkJob.perform_later(user.id, claims[:client_id], code, (redirect_uri if redirect_uri.is_a?(String)).presence)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { apple_link: "User #{user.id}" })
    end

    # The newest token is the one that works: a person who took HiCoach off their Apple Account and signs in again
    # gets a new one. Also for an account closed in the meantime: the sweep then ends it.
    def self.keep(user_id, client_id, code, redirect_uri)
      return unless on?

      token = client.refresh_token(client_id:, code:, redirect_uri:)
      link = AppleLink.create_or_find_by!(user_id:, client_id:) { _1.refresh_token = token }
      link.update!(refresh_token: token)
    end

    # Ends each at Apple, then forgets it. Raises Unavailable, and keeps the rest for the next try.
    def self.end_all(user)
      return unless on?

      user.apple_links.each do |link|
        client.revoke(client_id: link.client_id, refresh_token: link.refresh_token)
        link.destroy!
      end
    end
  end
end
