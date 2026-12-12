require "test_helper"

# The guard on the rehearsal's contact scrub (Import::V1::ContactScrub): v2's schema cannot grow a
# column that could hold a contact without someone deciding what a rehearsal does with it.
class Import::V1::ContactColumnsTest < ActiveSupport::TestCase
  Scrub = Import::V1::ContactScrub

  # A column with one of these in its name could hold an address, a number, or an id that reaches a
  # person or their account outside v2. Any JSON column could too, whatever it is called.
  SUSPECT = Regexp.union(%w[mail phone mobile whatsapp telegram wechat instagram facebook handle sms fax number contact
                            token uid account customer consent payment_method recipient beneficiary device push fcm apns
                            google apple airwallex stripe intent address jti login username invitee msisdn])
  # Shorter words, which would match inside other words, count only as a whole part of the name:
  # "hp_no" and "tel" do, "accepted_at" does not.
  SUSPECT_PARTS = %w[tel hp cell cc bcc].freeze

  # v2's own tables, then the job queue, the cache and the live connection's tables, which v2 writes
  # but the import never does.
  SCHEMA = Rails.root.join("db/schema.rb").read
  OTHER_SCHEMAS = %w[queue cache cable].to_h { [ _1, Rails.root.join("db/#{_1}_schema.rb").read ] }

  # "table.column" => the column's type, for every column a schema file defines.
  def columns(schema)
    table = nil
    schema.each_line.with_object({}) do |line, found|
      table = Regexp.last_match(1) if line =~ /create_table "(\w+)"/
      found["#{table}.#{Regexp.last_match(2)}"] = Regexp.last_match(1) if line =~ /^\s+t\.(\w+) "(\w+)"/
    end
  end

  def decided = Scrub::RULES.map(&:name) + Scrub::LEFT.values.flatten

  def suspect_name?(name)
    column = name.split(".").last
    column.match?(SUSPECT) || column.split("_").intersect?(SUSPECT_PARTS)
  end

  # The columns nobody has decided about. In Rails' own tables any text is suspect too: a queued
  # job's arguments, for one, can name a mail's recipient.
  def undecided(schema, text_too: false)
    columns(schema).select do |name, type|
      type.start_with?("json") || suspect_name?(name) || (text_too && type.in?(%w[text binary]))
    end.keys - decided
  end

  test "every column that could hold a contact is replaced by the scrub or listed as left, with the reason" do
    assert_empty undecided(SCHEMA), <<~WHAT
      db/schema.rb has columns that could hold a contact, and the rehearsal's contact scrub has not been
      told about them. For each one, in backend/app/services/import/v1/contact_scrub.rb, either add a
      rule to RULES so that a rehearsal replaces or blanks it, or add it to LEFT under the reason it
      reaches nobody outside v2. Then add it to the table in docs/deploy/rehearsal.md.
    WHAT
  end

  test "the job queue, the cache and the live connection's tables hold no column nobody decided about" do
    OTHER_SCHEMAS.each do |name, schema|
      assert_empty undecided(schema, text_too: true), "db/#{name}_schema.rb: decide in ContactScrub::LEFT, with the reason"
    end
  end

  # A text column a model keeps JSON in could hold a contact as a JSON column can, and the guard
  # above sees only its type, text. No model does this yet.
  test "no model keeps JSON in a text column, which the guard could not see" do
    found = Rails.root.glob("app/models/**/*.rb").select { _1.read.match?(/^\s*(?:serialize|store)\s+:/) }
    assert_empty found.map { _1.relative_path_from(Rails.root).to_s }, <<~WHAT
      A model keeps JSON in a text column (serialize or store). Decide what the rehearsal's contact scrub
      does with that column, in RULES or LEFT, then let this test list the model as decided.
    WHAT
  end

  test "a new column that could hold a contact fails the guard until someone decides" do
    grown = SCHEMA + <<~RUBY
      create_table "devices", id: :uuid, force: :cascade do |t|
        t.uuid "user_id", null: false
        t.string "push_token", null: false
        t.string "parent_phone"
        t.jsonb "extras", default: {}, null: false
        t.string "model"
        t.string "hp_no"
        t.string "tel"
        t.string "username"
        t.string "accepted_at"
      end
    RUBY

    assert_equal %w[devices.push_token devices.parent_phone devices.extras devices.hp_no devices.tel devices.username],
                 undecided(grown)
  end

  test "the scrub's two lists name only columns the schema has, each once" do
    assert_empty decided - ([ SCHEMA ] + OTHER_SCHEMAS.values).flat_map { columns(_1).keys }
    assert_equal decided.uniq, decided
    assert(Scrub::LEFT.keys.all? { _1.length > 20 })
  end
end
