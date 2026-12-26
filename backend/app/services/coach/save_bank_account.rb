module Coach
  # The coach adds or replaces the bank account their payouts go to (spec, "Payouts and earnings",
  # 9 Dec 2026): a Singapore account at a bank on the list. The account number and the name on the
  # account go to Airwallex, which saves them as a payout recipient; HiCoach keeps Airwallex's id
  # for it, the bank and the last 4 digits. Nothing here writes the number to the database or a log.
  #
  # A coach has one bank account at a time. The one this replaces is removed from Airwallex; if
  # Airwallex can't be reached for that, its row stays with replaced_at set, to be removed later.
  # The coach is emailed when one is replaced (BankAccountMailer), whoever did it.
  class SaveBankAccount
    # Airwallex's limits for the name on an account.
    NAME_LENGTH = (2..200)
    # The same account sent again this soon was pressed again after a lost answer.
    PRESSED_AGAIN = 10.minutes

    def initialize(coach_profile, bank:, account_number:, account_name:, now:)
      @coach = coach_profile
      @bank = Payouts::Banks.find(bank)
      @number = account_number.to_s.gsub(/[\s-]/, "")
      @name = account_name.to_s.squish
      @now = now
    end

    # An account in place of another waits for its first payout (CoachBankAccount.pays_from), and the coach is told in
    # the app and by email, also when it is the same one typed again: HiCoach keeps only the last 4 digits, so it can't know that it is the same account.
    #
    # Returns the CoachBankAccount. Raises ::Requests::Refused (bank_unknown, bank_account_number,
    # bank_account_name, bank_account_refused, payouts_off) and Payments::Unavailable.
    def call
      check!
      gateway = Payments.gateway
      recipient_id = create_recipient(gateway)
      old, again = nil
      account = begin
        CoachLock.with(@coach) do
          old = @coach.bank_accounts.current.first
          old&.update!(replaced_at: @now)
          saved = @coach.bank_accounts.new(recipient_id: recipient_id, bank: @bank.code, last4: @number.last(4))
          again = old && pressed_again?(old)
          if again
            # Everything stays as the first press left it, its day too.
            saved.update!(old.slice(:pays_from, :created_at))
          else
            saved.update!(pays_from: (CoachBankAccount.pays_from(@now) if old))
            tell_changed(saved) if old
          end
          saved
        end
      rescue ActiveRecord::ConnectionFailed
        # The database may have saved it and only the answer was lost. Without its recipient the coach couldn't be
        # paid; one that nobody uses does no harm at Airwallex.
        raise
      rescue StandardError
        remove(gateway, recipient_id)
        raise
      end
      tell(account) if old && !again
      old.destroy! if old && remove(gateway, old.recipient_id)
      account
    end

    private

    def check!
      refuse("bank_unknown") unless @bank
      unless @number.match?(/\A\d+\z/) && @bank.digits.include?(@number.length)
        refuse("bank_account_number", "#{@bank.name} account numbers have #{@bank.digits_line}.")
      end
      refuse("bank_account_name") unless NAME_LENGTH.cover?(@name.length)
      refuse("payouts_off") unless Payments.on?
    end

    def pressed_again?(old)
      old.bank == @bank.code && old.last4 == @number.last(4) && @now - old.created_at < PRESSED_AGAIN
    end

    def tell_changed(account)
      Notify.record(user: @coach.user, kind: "bank_account_changed", data: { bank_account: account.line, pays_from: account.pays_from.iso8601, id_waits: id_waits? })
    end

    # No Sunday can be promised while the first payout waits for the check of the ID.
    def id_waits? = Payouts::IdFirst.waits?(@coach)

    def create_recipient(gateway)
      gateway.create_recipient(swift_code: @bank.swift, account_number: @number, account_name: @name)
    rescue Payments::BankAccountRefused => e
      Rails.logger.warn("Bank account refused for coach #{@coach.id}: #{e.message}")
      refuse("bank_account_refused")
    end

    # The new account already stands, so a queue that can't take the email must not turn it into an error.
    def tell(account)
      BankAccountMailer.replaced(@coach.user, account.last4, @now, account.pays_from, id_waits: id_waits?).deliver_later if Emails.can_reach?(@coach.user)
    rescue StandardError => e
      Rails.logger.error("SaveBankAccount: the email about a new bank account wasn't queued (#{e.class})")
    end

    # True when Airwallex no longer has the recipient.
    def remove(gateway, recipient_id)
      gateway.delete_recipient(recipient_id)
      true
    rescue Payments::Unavailable => e
      Rails.logger.warn("Bank account #{recipient_id} is still saved with Airwallex: #{e.message}")
      false
    end

    def refuse(code, message = Copy.refusal(code))
      raise ::Requests::Refused.new(code, message)
    end
  end
end
