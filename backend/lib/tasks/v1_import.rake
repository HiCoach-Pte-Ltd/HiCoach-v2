namespace :v1 do
  # The one-time import from v1 (docs/superpowers/plans/2026-12-12-v1-import.md). It reads a restored
  # copy of v1's database, never the live one, and prints counts only.
  #   V1_DATABASE_URL=postgres://... bin/rails v1:import            a dry run: counts, nothing written
  #   V1_DATABASE_URL=postgres://... WRITE=1 bin/rails v1:import    writes to v2
  # V1_TEST_ACCOUNTS adds made-up accounts to leave out, beside every @hicoach.com address:
  # "someone@example.com,@example.org".
  desc "Import v1's data from the copy at V1_DATABASE_URL: a dry run unless WRITE=1"
  task import: :environment do
    url = ENV["V1_DATABASE_URL"].presence || abort("Give the restored copy of v1's database: V1_DATABASE_URL=postgres://...")
    extra = ENV["V1_TEST_ACCOUNTS"].to_s.split(",").map { _1.strip.downcase }.compact_blank

    Import::V1::Source.connect!(url: url)
    puts Import::V1::Run.call(write: ENV["WRITE"] == "1", test_accounts: Import::V1::People::TEST_ACCOUNTS + extra)
  rescue Import::V1::Source::NotReadOnly, Import::V1::Run::AlreadyImported, Import::V1::Run::Stopped, Import::V1::Quiet::Reached => error
    abort error.message
  end
end
