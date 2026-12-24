# MUTATE=1: the money rules put wrong in HiCoach on purpose, to see that the worlds find each of them. Never part of a real run.
require "#{APP}/config/environment" unless defined?(Rails)
LeftOverPayment.define_singleton_method(:goes_back?) { |*| false }                                  # M126: nothing goes back to the card
Credits::Settle.prepend(Module.new { private def keep_expired = nil })                              # M158: the hour stays gone
Payments::Chargeback.prepend(Module.new { private def in_all(ds) = ds.select(&:money_taken?).sum(&:amount_cents) + ds.sum(&:newly_refunded_cents) }) # M178: twice
GroupClasses::WasHeld.define_singleton_method(:unknown?) { |*| false }                             # M164: charged without asking
GroupClass.prepend(Module.new { def missed_by_coach? = false })                                    # M129
