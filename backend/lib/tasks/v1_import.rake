namespace :v1 do
  # The one-time import from v1 (docs/superpowers/plans/2026-12-12-v1-import.md). It reads a restored
  # copy of v1's database, never the live one, and prints counts only.
  #   V1_DATABASE_URL=postgres://... bin/rails v1:import            a dry run: counts, nothing written
  #   V1_DATABASE_URL=postgres://... WRITE=1 bin/rails v1:import    writes to v2
  # V1_TEST_ACCOUNTS adds made-up accounts to leave out, beside every @hicoach.com address:
  # "someone@example.com,@example.org".
  #
  # On the rehearsal site, and only there, the same run also replaces every email address and blanks
  # every phone number before anything is kept (Import::V1::ContactScrub). The site says it is the
  # rehearsal by naming its own database in HICOACH_REHEARSAL_DATABASE; nothing on the command line
  # turns the scrub on or off. V1_KEEP_EMAILS lists the few addresses to leave as they are, comma
  # separated. Give it from a secret, not typed where a shell keeps its history.
  desc "Import v1's data from the copy at V1_DATABASE_URL: a dry run unless WRITE=1"
  task import: :environment do
    url = ENV["V1_DATABASE_URL"].presence || abort("Give the restored copy of v1's database: V1_DATABASE_URL=postgres://...")
    extra = ENV["V1_TEST_ACCOUNTS"].to_s.split(",").map { _1.strip.downcase }.compact_blank
    scrub = Import::V1::ContactScrub.from(ENV)

    Import::V1::Source.connect!(url: url)
    newest = Import::V1::Source.newest
    puts "The last booking or message in this copy of v1: #{newest ? "#{Copy.day_time(newest)} #{newest.year}" : 'none'}. Older than the moment v1 stopped? Then it's the wrong copy."
    puts Import::V1::Noted.lines
    puts Import::V1::Run.call(write: ENV["WRITE"] == "1", test_accounts: Import::V1::People::TEST_ACCOUNTS + extra, scrub: scrub)
    # Postgres counts its tables by itself now and then. Done while the import was still writing, that count says 0 rows, and
    # v1:check then took minutes instead of seconds (docs/deploy/cutover.md, "How long each step took"). It changes no row.
    # HiCoach's own tables by name: for the others Postgres says "permission denied", which on the page means a bad copy.
    connection = ApplicationRecord.connection
    connection.execute("ANALYZE #{connection.tables.map { connection.quote_table_name(_1) }.join(', ')}") if ENV["WRITE"] == "1"
  rescue Import::V1::Source::NotReadOnly, Import::V1::Run::AlreadyImported, Import::V1::Run::Stopped, Import::V1::Quiet::Reached,
         Import::V1::ContactScrub::Refused, Import::V1::AboutCoaches::ColumnsNotAsExpected => error
    abort error.message
  end

  # Before the import on the live server: deletes everything in v2, and leaves its tables there, empty. It refuses, and
  # changes nothing, when anything is there that the night doesn't expect (Import::V1::Emptying): the jobs running, a
  # person who joined v2 themselves, or real money. What it named is let go by giving it back, once each was looked at:
  #   bin/rails v1:empty
  #   MONEY_ROWS=42 PEOPLE=1 SETTLED=int_a,int_b bin/rails v1:empty
  desc "Empty v2 before importing: only with the jobs off, and nobody and no money there that wasn't looked at first"
  task empty: :environment do
    rows, people = %w[MONEY_ROWS PEOPLE].map do |name|
      Integer(ENV.fetch(name, "0"), 10, exception: false) || abort("#{name} is a number. Nothing was deleted.")
    end
    Import::V1::Emptying.new(money_rows: rows, people: people, settled: ENV.fetch("SETTLED", "").split(",")).check!
    # HiCoach closed for a short while stays closed: hicoach.app is open to everybody.
    closed = Paused.standing&.slice(:reason, :sign_in_shut, :cards_stopped, :let_in_emails, :started_at)
    Import::V1::Emptying.empty!
    Pause.create!(closed) if closed
    puts "v2 is empty. Put the staff list back next: bash live.sh staff (on another server: bin/rails admin:payout_approver EMAIL=...)."
  rescue Import::V1::Emptying::Refused => error
    abort error.message
  end

  # After a written import: v2 books each moved weekly lesson 4 weeks ahead, reserving credit as it
  # does for every weekly lesson, and tells nobody (Import::V1::FillForward). Prints counts only.
  #   bin/rails v1:fill_forward            a dry run: counts, nothing written
  #   WRITE=1 bin/rails v1:fill_forward    writes to v2
  desc "Book v1's moved weekly lessons 4 weeks ahead: a dry run unless WRITE=1"
  task fill_forward: :environment do
    puts Import::V1::FillForward.call(write: ENV["WRITE"] == "1")
  rescue Import::V1::FillForward::NothingImported, Import::V1::Run::Stopped, Import::V1::Quiet::Reached => error
    abort error.message
  end

  # After the import: coaches' real photos and intro videos, from a folder that holds copies of v1's files, each under
  # its v1 name (Import::V1::Files). Without a folder it prints the names of the files to copy, which are random letters.
  #   V1_DATABASE_URL=postgres://... bin/rails v1:files                              the names, a line each: "file: ..."
  #   V1_DATABASE_URL=postgres://... V1_FILES_DIR=/path bin/rails v1:files            a dry run: counts, nothing written
  #   V1_DATABASE_URL=postgres://... V1_FILES_DIR=/path WRITE=1 bin/rails v1:files    puts them in v2's storage
  desc "Move coaches' photos and intro videos from copies of v1's files at V1_FILES_DIR: a dry run unless WRITE=1"
  task files: :environment do
    url = ENV["V1_DATABASE_URL"].presence || abort("Give the restored copy of v1's database: V1_DATABASE_URL=postgres://...")
    folder = ENV["V1_FILES_DIR"].presence
    abort "There is no folder at V1_FILES_DIR." if folder && !File.directory?(folder)

    Import::V1::Source.connect!(url: url)
    if folder
      puts Import::V1::Files.call(folder: folder, write: ENV["WRITE"] == "1")
    else
      names = Import::V1::Files.wanted
      puts "Files to copy from v1's storage: #{names.size}. Nothing was written.", names.map { "file: #{_1}" }
    end
  rescue Import::V1::Source::NotReadOnly, Import::V1::Files::NothingImported, Import::V1::Files::NoPlace, Import::V1::ContactScrub::Refused => error
    abort error.message
  rescue MediaStore::Unavailable
    abort "v2's storage can't be reached now. What was moved so far stays. Run it again."
  end

  # Who should have a saved card once Stripe's cards are at Airwallex (Import::V1::SavedCards). Before the import, to
  # compare with Stripe's export; after it, to see who still has none in v2. Writes nothing, prints counts and v2 ids.
  #   V1_DATABASE_URL=postgres://... bin/rails v1:cards_expected
  desc "Count who should have a saved card in v2, from the copy of v1 at V1_DATABASE_URL"
  task cards_expected: :environment do
    url = ENV["V1_DATABASE_URL"].presence || abort("Give the restored copy of v1's database: V1_DATABASE_URL=postgres://...")
    Import::V1::Source.connect!(url: url)
    puts Import::V1::SavedCards.call
  rescue Import::V1::Source::NotReadOnly => error
    abort error.message
  end

  # Before the night, on a server with the live Airwallex keys: asks Airwallex about each card in the list it sent back
  # (Import::V1::CardsLookup). It only asks, writes nothing and prints counts. Needs no copy of v1.
  #   V1_CARDS_LIST=/path/list.csv bin/rails v1:cards_lookup
  desc "Look up each card of Airwallex's list at V1_CARDS_LIST at Airwallex, and count what is right and wrong"
  task cards_lookup: :environment do
    path = ENV["V1_CARDS_LIST"].presence || abort("Give the list Airwallex sent back: V1_CARDS_LIST=/path/list.csv")
    abort "There is no file at V1_CARDS_LIST." unless File.file?(path)

    puts Import::V1::CardsLookup.call(list: File.read(path))
  rescue Import::V1::Cards::BadList, Import::V1::CardsLookup::NoAirwallex => error
    abort error.message
  end

  # After the import: the saved cards that moved from Stripe, from the list Airwallex gives back (Import::V1::Cards).
  # The list is a CSV file on this machine. Keep it out of the repository and out of chats. Prints counts and v2 ids.
  # WRITE=1 needs the live Airwallex keys: it asks Airwallex about each card first, and writes only those that are ready.
  #   V1_DATABASE_URL=postgres://... V1_CARDS_LIST=/path/list.csv bin/rails v1:cards            a dry run
  #   V1_DATABASE_URL=postgres://... V1_CARDS_LIST=/path/list.csv WRITE=1 bin/rails v1:cards    writes to v2
  desc "Give moved people their saved cards, from Airwallex's list at V1_CARDS_LIST: a dry run unless WRITE=1"
  task cards: :environment do
    url = ENV["V1_DATABASE_URL"].presence || abort("Give the restored copy of v1's database: V1_DATABASE_URL=postgres://...")
    path = ENV["V1_CARDS_LIST"].presence || abort("Give the list Airwallex sent back: V1_CARDS_LIST=/path/list.csv")
    abort "There is no file at V1_CARDS_LIST." unless File.file?(path)

    Import::V1::Source.connect!(url: url)
    puts Import::V1::Cards.call(list: File.read(path), write: ENV["WRITE"] == "1")
  rescue Import::V1::Source::NotReadOnly, Import::V1::Cards::NothingImported, Import::V1::Cards::BadList, Import::V1::CardsLookup::NoAirwallex, Import::V1::Run::Stopped,
         Import::V1::Quiet::Reached, Import::V1::ContactScrub::Refused => error
    abort error.message
  end

  # After the import and the fill forward, with v2's job workers still off: the numbers of the go or
  # no-go check (Import::V1::Checks). Reads the copy of v1 and v2 and writes nothing. It ends with an
  # error when a number fails.
  #   V1_DATABASE_URL=postgres://... bin/rails v1:check
  desc "Print the go or no-go numbers: v2 against the copy of v1 at V1_DATABASE_URL"
  task check: :environment do
    url = ENV["V1_DATABASE_URL"].presence || abort("Give the restored copy of v1's database: V1_DATABASE_URL=postgres://...")
    Import::V1::Source.connect!(url: url)
    result = Import::V1::Checks.call
    puts result
    exit 1 unless result.go?
  rescue Import::V1::Source::NotReadOnly, Import::V1::Checks::NothingImported => error
    abort error.message
  end

  # After a rehearsal's import: whose credit in v1 the import left behind, how much and why (Import::V1::CreditLeft).
  # Ids only, as what a job prints is kept in the server's log. Writes nothing.
  #   V1_DATABASE_URL=postgres://... bin/rails v1:credit_left
  desc "List the credit in v1 that didn't move, by v1 and v2 ids"
  task credit_left: :environment do
    url = ENV["V1_DATABASE_URL"].presence || abort("Give the restored copy of v1's database: V1_DATABASE_URL=postgres://...")
    Import::V1::Source.connect!(url: url)
    puts Import::V1::CreditLeft.list
  rescue Import::V1::Source::NotReadOnly, Import::V1::Checks::NothingImported => error
    abort error.message
  end

  # One statement for each coach of what they earned in v1, for their tax (Import::V1::CoachStatements). It needs no
  # import, writes nothing to v2 and sends nothing. The files hold real names, addresses and money, and each is named
  # after the address it is for: the folder must be private and outside the repository. Prints counts and v1 ids.
  #   V1_DATABASE_URL=postgres://... bin/rails v1:coach_statements                              counts, nothing written
  #   V1_DATABASE_URL=postgres://... V1_STATEMENTS_DIR=/path bin/rails v1:coach_statements      a PDF for each coach
  desc "Make each coach's statement of what they earned in v1, in the folder V1_STATEMENTS_DIR"
  task coach_statements: :environment do
    url = ENV["V1_DATABASE_URL"].presence || abort("Give the restored copy of v1's database: V1_DATABASE_URL=postgres://...")
    folder = ENV["V1_STATEMENTS_DIR"].presence
    abort "There is no folder at V1_STATEMENTS_DIR." if folder && !File.directory?(folder)
    abort "V1_STATEMENTS_DIR is inside the code's own folder. Choose a private one outside it." if folder && "#{File.realpath(folder)}/".start_with?("#{Rails.root.parent.realpath}/")
    extra = ENV["V1_TEST_ACCOUNTS"].to_s.split(",").map { _1.strip.downcase }.compact_blank

    Import::V1::Source.connect!(url: url)
    puts Import::V1::CoachStatements.call(folder: folder, test_accounts: Import::V1::People::TEST_ACCOUNTS + extra)
  rescue Import::V1::Source::NotReadOnly => error
    abort error.message
  rescue SystemCallError => error
    # Its own message names the file, which is a coach's address, and a server keeps what is printed.
    abort "A statement couldn't be written to the folder (#{error.class.name.demodulize}). Some may be there. Run it again."
  end
end
