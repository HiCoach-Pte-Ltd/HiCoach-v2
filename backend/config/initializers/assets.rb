# Be sure to restart your server when you modify this file.

# Version of your assets, change this if you want to expire all your assets.
Rails.application.config.assets.version = "1.1"

# Add additional assets to the asset load path.
# Rails.application.config.assets.paths << Emoji.images_path

# The student pages' text sizes and line heights are written in px, as docs/brand.md gives them, and sent as rem,
# so they follow the text size a person sets in their browser (16px is its usual size). Change the version above
# with this: a file's name comes from what is written in it, not from what is sent.
class TextSizesInRem < Propshaft::Compiler
  def compile(asset, input)
    return input unless asset.logical_path.to_s == "web.css"

    input.gsub(/(?<![\w-])(?:font|font-size|line-height):[^;}]+/) do |rule|
      rule.gsub(/(\d+(?:\.\d+)?)px/) { "#{$1.to_f / 16}rem" }
    end
  end
end
Rails.application.config.assets.compilers << [ "text/css", TextSizesInRem ]
