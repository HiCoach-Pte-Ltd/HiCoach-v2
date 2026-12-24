# MUTATE=1: the money rules put wrong in HiCoach on purpose, to see that the worlds find each of them. Never part of a real run.
require "#{APP}/config/environment" unless defined?(Rails)
LeftOverPayment.define_singleton_method(:goes_back?) { |*| false }                                  # M126: nothing goes back to the card
Credits::Settle.prepend(Module.new { private def keep_expired = nil })                              # M158: the hour stays gone
