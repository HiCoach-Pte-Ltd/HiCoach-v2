require "test_helper"

# A staff table wider than a phone scrolls inside its own box, which the keyboard reaches, so the page itself never
# goes sideways (docs/brand.md; found on the student page, 22 Dec 2026). Read from the views, so a new table counts too.
class AdminTablesTest < ActiveSupport::TestCase
  # Printed as a PDF for a bank: a scroll box would cut its tables off on paper.
  PRINTED = %w[disputes/evidence.html.erb].freeze

  test "every table on the staff pages is in a box that scrolls" do
    root = Rails.root.join("app/views/admin")
    open = root.glob("**/*.html.erb").reject { PRINTED.include?(_1.relative_path_from(root).to_s) }.select do |view|
      source = view.read
      source.scan(/<table/).size != source.scan(/<div class="admin-table-scroll"[^\n]*>\s*<table/).size
    end
    assert_empty open.map { _1.relative_path_from(root).to_s }
  end
end
