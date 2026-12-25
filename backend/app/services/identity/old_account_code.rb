module Identity
  # The code that shows one person holds both accounts (Admin::OldAccounts): it goes to the first account's email and is
  # typed signed in to the second. It moves nothing by itself.
  module OldAccountCode
    PURPOSE = "old_account".freeze

    def self.ask(join) = OldAccountCodeJob.perform_later(join.id)

    # The job's work. Nothing goes out once it was stopped, is over or the code was typed.
    def self.send_code(join_id)
      join = AccountJoin.open.find_by(id: join_id, code_ok_at: nil)
      return if join.nil? || Access.refused?(join.first) || Emails.sample?(join.first)

      EmailCodes.send_to(join.first.email, purpose: PURPOSE, name: Copy.first_name(join.first.name), new_email: masked(join.second.email))
    end

    # "l...@gmail.com": enough for its owner to know it, not enough to write to somebody else's.
    def self.masked(email) = email.sub(/\A(.).*@/, '\1...@')

    # True when it was the right one. A wrong try stays counted (EmailCodes).
    def self.finish(join, code)
      join.with_lock do
        next false unless AccountJoin.open.exists?(id: join.id, code_ok_at: nil) && EmailCodes.redeem(join.first.email, code, purpose: PURPOSE)

        join.update!(code_ok_at: Time.current)
      end
    end
  end
end
