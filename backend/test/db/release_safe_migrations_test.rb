require "test_helper"

# A release changes the database first, and the version before runs on it for some minutes, or for longer when a release
# is taken back (docs/deploy/live.md). So a migration may add, and may not take away, rename or demand what the version
# before still uses or doesn't know about. That is done in two releases: first the code stops using it, then it goes.
#
# A migration that is safe all the same says why in a comment that starts "# Safe for the version before:".
class ReleaseSafeMigrationsTest < ActiveSupport::TestCase
  # Older ones ran before there was a live server.
  FROM = 20261225000000
  WHY = /^\s*# Safe for the version before: \S/
  UNSAFE = {
    /\b(remove_(column|columns|reference|belongs_to|timestamps)|rename_(column|table)|drop_table|DROP (TABLE|COLUMN))\b/i =>
      "takes away or renames what the version before still uses",
    /\bchange_column(\s|\()|\bALTER COLUMN\b.*\bTYPE\b/i => "changes a column's type, which also rewrites the whole table under a lock",
    /\bchange_column_null\b.*\bfalse\b|\bSET NOT NULL\b/i => "refuses rows the version before saves without that column",
    /\b(add_(column|reference|belongs_to))\b(?!.*\bdefault:).*\bnull: false/ => "refuses rows the version before saves, which don't have the new column"
  }.freeze

  # Why this migration isn't safe, read from what it does going up.
  def unsafe(source)
    return [] if source.match?(WHY)

    up = source.gsub(/^\s*#.*$/, "").split(/^\s*def down\b/).first
    UNSAFE.filter_map { |pattern, why| "#{up[pattern].strip}: #{why}" if up.match?(pattern) }
  end

  test "no migration breaks the version before" do
    found = Dir[Rails.root.join("db/migrate/*.rb")].sort.select { File.basename(_1).to_i >= FROM }
                                                  .flat_map { |file| unsafe(File.read(file)).map { "#{File.basename(file)}: #{_1}" } }
    assert_empty found, found.join("\n")
  end

  test "what breaks the version before is found, and what adds is not" do
    [ "remove_column :lessons, :title", "rename_column :lessons, :title, :name", "drop_table :fees", "change_column :lessons, :title, :text",
      "change_column_null :lessons, :fee_id, false", "add_column :lessons, :fee, :integer, null: false",
      "add_reference :lessons, :fee, type: :uuid, null: false" ].each { |line| assert_equal 1, unsafe("def change\n  #{line}\nend").size, line }
    [ "add_column :lessons, :fee, :integer", "add_column :lessons, :fee, :integer, null: false, default: 0", "create_table :fees",
      "change_column_null :lessons, :fee_id, true", "# remove_column :lessons, :title" ].each { |line| assert_empty unsafe("def change\n  #{line}\nend"), line }
    assert_empty unsafe("def up\n  add_column :lessons, :fee, :integer\nend\n\ndef down\n  remove_column :lessons, :fee\nend")
    assert_empty unsafe("# Safe for the version before: nothing has read it since #900.\ndef change\n  remove_column :lessons, :title\nend")
  end
end
