require "test_helper"
require "support/v1_database"

# Someone who had no name in the old app (question P34). Until they give one, nobody is shown a part of their email:
# their coach reads "New student", and no sentence is broken by it ("Hi New", or one that starts with "the student").
class Import::V1::NoNameTest < ActionDispatch::IntegrationTest
  include V1Database::Connected

  # Monday 1 Mar 2027, noon in Singapore, as checks_test.rb.
  NOW = Time.utc(2027, 3, 1, 4)
  EMAIL_START = "qzx.moh77".freeze

  # The made-up v1 with a name taken from each of these people.
  def import(*people)
    ids = people.map { V1Database.id(_1) }
    rows = Import::V1::Source.method(:rows)
    nameless = lambda do |sql|
      rows.call(sql).each do |row|
        next unless sql == Import::V1::People::USERS && ids.include?(row["id"])

        row.merge!("first_name" => " ", "last_name" => nil, "email" => "#{EMAIL_START}.#{ids.index(row['id'])}@oldapp.example")
      end
    end
    travel_to(NOW)
    Import::V1::Source.stub(:rows, nameless) { Import::V1::Run.call(write: true) }
    Import::V1::FillForward.call(write: true)
  end

  def words(value)
    case value
    when Hash then value.values.flat_map { words(_1) }
    when Array then value.flat_map { words(_1) }
    when String then [ value ]
    else []
    end
  end

  def signed_in(user)
    user.update!(password: "correct-horse")
    post "/api/v1/sessions", params: { email: user.email, password: "correct-horse" }, as: :json
    bearer(response.parsed_body.fetch("token"))
  end

  # A part of the email, "New" standing for a name, or a sentence that starts in small letters.
  FAULTS = Regexp.union(/qzx|moh77/i, /(?<![\p{L}"])New(?='s|[,.]| (?:is|has|pays|gets|was|didn't|accepts|picks|to)\b|\z)/,
                        /(?:\A|[.?!:] )the student\b(?!\z)/, /Hi the student/)

  def faults(texts) = texts.grep(FAULTS)

  test "their coach sees New student on every screen, and no part of the email" do
    import(:lisa)
    lisa = moved(:lisa)
    assert_equal [ "New student", true ], [ lisa.name, lisa.name_needed ]
    assert_equal "New student", lisa.learners.sole.name

    learner = lisa.learners.sole
    coach = moved(:daniel).coach_profile
    headers = signed_in(coach.user)
    lessons = Lesson.where(coach_profile: coach, payer: lisa)
    assert_operator lessons.count, :>, 5
    chat = Conversation.find_by!(coach_profile: coach, person: lisa)
    paths = %w[home schedule?from=2027-02-01&to=2027-02-28 schedule?from=2027-03-01&to=2027-03-28 lessons requests briefing students
               students/overview conversations conversations/people stats earnings wallet students_away group_classes reviews
               income_statement?from=2027-02-01&to=2027-02-28]
    paths += [ "students/#{learner.id}", "students/#{learner.id}/history", "conversations/#{chat.id}" ]
    lessons.each { |lesson| paths += [ "lessons/#{lesson.id}", "lessons/#{lesson.id}/cancellation_preview", "lessons/#{lesson.id}/reschedule_options", "lessons/#{lesson.id}/weather_options" ] }
    named = 0
    bad = []
    paths.each do |path|
      get "/api/v1/coach/#{path}", headers: headers
      texts = words(response.parsed_body)
      named += texts.count("New student")
      bad.concat(faults(texts))
    end
    assert_operator named, :>, 5
    assert_empty bad.uniq
  end

  test "a class list, a notice, a message to them and the income statement show no part of it" do
    import(:lisa)
    lisa = moved(:lisa)
    learner = lisa.learners.sole
    coach = moved(:daniel).coach_profile
    starts = NOW + 2.days
    group_class = GroupClass.create!(coach_profile: coach, sport: sports(:tennis), title: "Juniors", starts_at: starts, ends_at: starts + 1.hour, rates: { "1" => 9000, "2" => 6000, "3" => 5000, "4" => 4000 },
                                     capacity: 4, min_students: 1, location_name: "Bishan", cancellation_window_hours: 24)
    GroupClassPlace.create!(group_class: group_class, learner: learner, payer: lisa, status: "confirmed")
    headers = signed_in(coach.user)
    get "/api/v1/coach/group_classes/#{group_class.id}", headers: headers
    assert_response :success
    said = [ words(response.parsed_body) ]
    assert_includes said.first, "New student"

    lesson = Lesson.where(coach_profile: coach, payer: lisa, status: "confirmed").first
    %w[lesson_hold_lost lesson_disagreed].each do |kind|
      notice = Notification.create!(user: coach.user, kind: kind, side: "coach", lesson: lesson, data: { "by" => lisa.name })
      message = Push::Words.for(notice)
      said << [ message.title, message.body ]
    end
    get "/api/v1/coach/income_statement/file?kind=csv&year=2027", headers: headers
    assert_response :success
    said << response.body.force_encoding("UTF-8").lines
    said << [ Copy.rain_ask_message(lisa.name, "Bishan", lesson.starts_at), CodeMailer.password_changed(lisa).text_part.body.to_s ]
    assert_empty faults(said.flatten)
    assert_match(/\AHi,/, said.last.last)
  end

  test "a coach without a name is listed by id for the night, and no name or email is printed" do
    import(:maya, :lisa)
    maya = moved(:maya)
    assert maya.name_needed
    assert_equal "New student", moved(:lisa).name
    assert_not_equal "New student", maya.name

    lines = Import::V1::Checks.call.lines
    listed = lines.index { _1.include?("coaches moved without a name, to be given one in v1 before the night: 1") }
    assert listed, lines.join("\n")
    assert_equal "    v1 coach ids: #{V1Database.id('coach-maya')}", lines[listed + 1]
    # Lisa here, and Tom, who has no name in the made-up v1.
    assert_includes lines, "note  people who aren't coaches moved without a name, who give one at their first sign-in: 2"
    assert_no_match(/qzx|moh77/i, lines.join)
  end
end
