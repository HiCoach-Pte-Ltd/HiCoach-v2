require "test_helper"

# The brand stylesheet and its fonts must be served by the asset pipeline
# (docs/brand.md). A missing font file would silently fall back to system fonts.
class BrandAssetsTest < ActiveSupport::TestCase
  FONTS = %w[
    Sora-SemiBold.woff2 Sora-Bold.woff2 Sora-ExtraBold.woff2
    PlusJakartaSans-Regular.woff2 PlusJakartaSans-Medium.woff2 PlusJakartaSans-SemiBold.woff2
  ].freeze

  test "brand stylesheet and every font it names are in the asset load path" do
    load_path = Rails.application.assets.load_path
    css = load_path.find("brand.css")
    assert css, "brand.css is missing"

    referenced = css.content.scan(/url\("([^"]+)"\)/).flatten
    assert_equal FONTS.sort, referenced.sort
    FONTS.each { |font| assert load_path.find(font), "#{font} is missing" }
  end

  test "primary brand colours match docs/brand.md" do
    css = Rails.application.assets.load_path.find("brand.css").content
    { "--emerald-500" => "#09C07A", "--emerald-700" => "#007D53", "--ink" => "#0B1311", "--paper" => "#F6FAF8" }.each do |token, hex|
      assert_includes css, "#{token}: #{hex}"
    end
  end
end
