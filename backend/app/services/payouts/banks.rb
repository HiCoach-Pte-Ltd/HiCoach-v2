module Payouts
  # The Singapore banks a coach can be paid at (spec, "Payouts and earnings", 9 Dec 2026). Each takes
  # instant transfers (FAST). swift is the bank's code on the Association of Banks in Singapore's
  # list of 29 Apr 2026, and digits is how long its savings and current account numbers are, from
  # the association's FAST fact sheet of 7 Jul 2026 (a POSB account has 9 digits, a DBS account 10).
  module Banks
    Bank = Data.define(:code, :name, :swift, :digits) do
      # "9 or 10 digits"
      def digits_line = "#{digits.join(' or ')} digits"
    end

    ALL = [
      Bank.new(code: "dbs", name: "DBS / POSB", swift: "DBSSSGSG", digits: [ 9, 10 ]),
      Bank.new(code: "ocbc", name: "OCBC", swift: "OCBCSGSG", digits: [ 10, 12 ]),
      Bank.new(code: "uob", name: "UOB", swift: "UOVBSGSG", digits: [ 10 ]),
      Bank.new(code: "standard_chartered", name: "Standard Chartered", swift: "SCBLSG22", digits: [ 10 ]),
      Bank.new(code: "hsbc", name: "HSBC", swift: "HSBCSGS2", digits: [ 12 ]),
      Bank.new(code: "citibank", name: "Citibank", swift: "CITISGSL", digits: [ 10 ]),
      Bank.new(code: "maybank", name: "Maybank", swift: "MBBESGS2", digits: [ 11 ]),
      Bank.new(code: "cimb", name: "CIMB", swift: "CIBBSGSG", digits: [ 10 ]),
      Bank.new(code: "bank_of_china", name: "Bank of China", swift: "BKCHSGSG", digits: [ 15 ]),
      Bank.new(code: "rhb", name: "RHB", swift: "RHBBSGSG", digits: [ 11 ]),
      Bank.new(code: "gxs", name: "GXS Bank", swift: "GXSPSGSG", digits: [ 10, 11 ]),
      Bank.new(code: "trust", name: "Trust Bank", swift: "TRBUSGSG", digits: [ 10 ]),
      Bank.new(code: "maribank", name: "MariBank", swift: "SSPISGSG", digits: [ 9 ])
    ].freeze

    def self.find(code) = ALL.find { _1.code == code.to_s }
  end
end
