module Coach
  # The coach's bank account screen (spec, "Payouts and earnings", 9 Dec 2026): the account payouts
  # go to, shown as its bank and last 4 digits, and the banks to pick from when adding or replacing
  # one. can_save is false where HiCoach has no Airwallex keys, so nothing can be saved.
  class BankAccountPage
    KEPT_LINE = "Your account number is saved with Airwallex, the payments company that sends your payouts. " \
                "HiCoach keeps only the last 4 digits.".freeze

    def self.account(coach_profile)
      account = coach_profile.bank_accounts.current.first
      account && { bank: account.bank, bank_name: account.bank_name, last4: account.last4, line: account.line }
    end

    def initialize(coach_profile)
      @coach = coach_profile
    end

    def call
      {
        bank_account: self.class.account(@coach),
        can_save: Payments.on?,
        kept_line: KEPT_LINE,
        banks: Payouts::Banks::ALL.map { { code: _1.code, name: _1.name, digits: _1.digits, digits_line: _1.digits_line } }
      }
    end
  end
end
