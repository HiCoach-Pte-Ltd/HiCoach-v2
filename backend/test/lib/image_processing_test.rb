require "test_helper"
require "image_processing/vips"

# Guards the image pipeline Active Storage uses to resize uploaded pictures
# (e.g. coach profile pictures). Since image_processing 2.0, ruby-vips must be
# listed in the Gemfile separately, and libvips must be installed on the machine;
# if either is missing, this test fails instead of uploads failing in production.
class ImageProcessingTest < ActiveSupport::TestCase
  test "Active Storage uses libvips for image variants" do
    assert_equal :vips, Rails.application.config.active_storage.variant_processor
  end

  test "resizes an image with libvips" do
    Dir.mktmpdir do |dir|
      source_path = File.join(dir, "source.png")
      Vips::Image.black(400, 300).write_to_file(source_path)

      resized = ImageProcessing::Vips.source(source_path).resize_to_limit(100, 100).call
      image = Vips::Image.new_from_file(resized.path)

      assert_equal [ 100, 75 ], [ image.width, image.height ]
    end
  end
end
