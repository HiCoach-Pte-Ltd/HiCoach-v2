require "test_helper"

# A staff table wider than a phone scrolls inside its own box, which the keyboard reaches, so the page itself never
# goes sideways (docs/brand.md; found on the student page, 22 Dec 2026). Read from the views, so a new table counts too.
class AdminTablesTest < ActiveSupport::TestCase
  # Printed as a PDF for a bank: a scroll box would cut its tables off on paper.
  PRINTED = %w[disputes/evidence.html.erb].freeze
  # A file sent to somebody, not a page of the panel: its rows stack on a phone by its own styles.
  SENT = %w[data_copies/show.html.erb].freeze

  test "every table on the staff pages is in a box that scrolls" do
    root = Rails.root.join("app/views/admin")
    open = root.glob("**/*.html.erb").reject { [ *PRINTED, *SENT ].include?(_1.relative_path_from(root).to_s) }.select do |view|
      source = view.read
      source.scan(/<table/).size != source.scan(/<div class="admin-table-scroll"[^\n]*>\s*<table/).size
    end
    assert_empty open.map { _1.relative_path_from(root).to_s }
  end

  # On a phone a row stacks, one line for each column with the column's name beside it, read from the table's head
  # (the admin layout's script): a table without one would be values with no names.
  test "every table on the staff pages names its columns" do
    root = Rails.root.join("app/views/admin")
    nameless = root.glob("**/*.html.erb").select { |view| view.read.then { _1.scan(/<table/).size != _1.scan(/<thead>/).size } }
    assert_empty nameless.map { _1.relative_path_from(root).to_s }
  end
end
