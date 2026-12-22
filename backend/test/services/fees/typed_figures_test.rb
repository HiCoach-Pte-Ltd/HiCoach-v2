require "test_helper"

# The fee can change (spec, "Changing the fee"), so no code may hold one of its figures, and only a few
# places may ask for the fee in force now. Everything else asks the lesson, class or purchase in hand for
# its own fee (HasFee). This reads the code as text, outside comments: it is cheap, and it fails the day
# someone types "3.6%" into a sentence or works a lesson's money out at today's fee.
class Fees::TypedFiguresTest < ActiveSupport::TestCase
  ROOT = Rails.root.join("..")
  CODE = %w[backend/app backend/lib backend/db/seeds backend/db/seeds.rb mobile/lib].freeze
  # The one file that names the first fee's numbers. (The migration that wrote the first row names them too.)
  FIGURES_IN = %w[backend/app/services/fees.rb].freeze
  FIGURES = [ /3\.6\s?%/, /S\$\s?1\.04/, /\b1\.04\b/, /\bminRateCents\b/,
              /\b(PERCENT_PER_THOUSAND|MINIMUM_CHARGE_CENTS|PACKAGE_FLAT_CENTS|PACKAGE_HOUR_CENTS|Fees::RULE|Fees::PACKAGE_RULE|Fees::FLAT_CENTS)\b/ ].freeze

  # Who may ask for the fee in force at a moment, and why. A new name here is a money decision: a lesson,
  # a class or a purchase that exists must be asked for its own fee instead.
  ASKS_BY_TIME = {
    "backend/app/services/fees/change.rb" => "entering and cancelling a change",
    "backend/app/services/fees/told.rb" => "telling coaches what the fee is until the change",
    "backend/app/controllers/admin/fees_controller.rb" => "the admin page shows the fee in force",
    "backend/app/models/concerns/has_fee.rb" => "the stamp: what is booked now takes the fee in force now",
    "backend/app/models/coach_sport.rb" => "the lowest rate a coach can set now",
    "backend/app/models/package.rb" => "the lowest price a package can have now",
    "backend/app/models/recurring_series.rb" => "a weekly lesson asked for now, before its lessons exist",
    "backend/app/services/coach/packages.rb" => "what a package sold now would bring the coach",
    "backend/app/services/coach/price_advice.rb" => "what a price typed now would bring the coach",
    "backend/app/services/coach/promo_codes.rb" => "what a code made now would leave the coach",
    "backend/app/services/lesson_links/check.rb" => "the lowest card payment of a lesson link not made yet, told to the coach; only words",
    "backend/app/services/packages/quote.rb" => "the lowest price a promo code may leave a package bought now; the purchase is stamped with this fee",
    "backend/app/services/series/extend.rb" => "a week whose lesson isn't made yet",
    "backend/app/services/import/v1/past_lessons.rb" => "a v1 lesson has the fee of the day it was booked",
    "backend/app/services/import/v1/upcoming_lessons.rb" => "a v1 lesson has the fee of the day it was booked"
  }.freeze
  ASK = /\bFees\.[a-z_]+/
  # Fees.words only joins words, and Fees::Change, Fees::Told and Fees::Sums are not asks.
  HARMLESS = %w[Fees.words].freeze

  def files
    CODE.flat_map { |path| ROOT.join(path).file? ? [ ROOT.join(path) ] : ROOT.join(path).glob("**/*.{rb,erb,rake,dart}") }
  end

  # The file's code, without the lines that are only a comment.
  def code(file) = file.readlines.reject { _1.match?(%r{\A\s*(#|//|<%#)}) }

  def path_of(file) = file.relative_path_from(ROOT).to_s

  test "the search reads the code it is meant to" do
    names = files.map { path_of(_1) }
    assert_operator names.size, :>, 500
    assert_includes names, "backend/app/services/lessons/payment.rb"
    assert_includes names, "mobile/lib/features/links/link_models.dart"
    assert_includes names, "backend/app/views/admin/fees/index.html.erb"
  end

  test "no fee figure is typed into the code" do
    typed = files.reject { FIGURES_IN.include?(path_of(_1)) }.flat_map do |file|
      code(file).grep(Regexp.union(FIGURES)).map { "#{path_of(file)}: #{_1.strip}" }
    end
    assert_empty typed, "A fee figure is typed here. Ask the lesson, class or purchase for its fee, or Fees.now for a booking still to be made."
  end

  test "only the listed files ask for the fee in force at a moment" do
    asking = files.select { |file| code(file).any? { |line| (line.scan(ASK) - HARMLESS).any? } }.map { path_of(_1) }
    assert_equal ASKS_BY_TIME.keys.sort, asking.sort,
                 "A file not in ASKS_BY_TIME asks Fees for a fee (or a listed one no longer does). Money for something that " \
                 "exists comes from its own fee: lesson.fee, group_class.fee, purchase.fee."
  end
end
