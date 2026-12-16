# What every story test shares (the stories table in docs/roadmap.md): read a page as a person reads it, and read a
# person's notices as the app's list shows them.
module StoryHelper
  # The words on the page that was just loaded, as a browser shows them (no tags or scripts, spaces squeezed).
  def page_text
    page = Nokogiri::HTML(response.body)
    page.css("script, style").each(&:remove)
    page.text.squish
  end

  # Fails, naming the words, unless the page shows each of them.
  def sees(*texts)
    shown = page_text
    texts.each { assert shown.include?(_1), "The page doesn't say: #{_1}" }
  end

  # The words of the row that opens [href] on the page just loaded (a lesson on Lessons or Home), or nil.
  def row_text(href) = css_select("a[href='#{href}']").first&.text&.squish

  def doesnt_see(*texts)
    shown = page_text
    texts.each { assert_not shown.include?(_1), "The page still says: #{_1}" }
  end

  # A person's notices as the app's list shows them (GET /api/v1/notifications): title, body, address.
  def notices_of(person)
    get "/api/v1/notifications", headers: auth(person)
    assert_response :ok
    response.parsed_body["notifications"].map { _1.slice("title", "body", "address") }
  end

  # The titles of the pushes that reached a person's phones, oldest first (Push::Fake, from with_push).
  # The pushes wait in jobs: run them first (perform_enqueued_jobs).
  def pushed_to(person, phones) = phones.sent.select { |device, _| device.user_id == users(person).id }.map { _2.title }

  # Signs into hicoach.app with the test-only password, as the sign-in page does, and comes back to [to].
  def web_sign_in(person, to:)
    post "/auth/password", params: { email: users(person).email, password: "correct-horse", return_to: to }
    assert_redirected_to to
  end
end
