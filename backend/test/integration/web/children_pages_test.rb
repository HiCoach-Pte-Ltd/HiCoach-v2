require "test_helper"

# "Your children" in a browser, hicoach.app/account/children (spec, "Parents and children",
# 9 Dec 2026). Sat 12 Dec 2026, 8:45 am: Lisa pays for her daughter Chloe, born in 2017, who has
# lessons with Daniel.
class WebChildrenPagesTest < ActionDispatch::IntegrationTest
  PAGE = "/account/children".freeze

  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)

  def sign_in_as_lisa
    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: PAGE }
    assert_redirected_to PAGE
  end

  test "signed out, the page asks to sign in and adds nobody" do
    get PAGE
    assert_response :ok
    assert_includes response.body, "Sign in to see the children you book lessons for."
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]

    assert_no_difference("Learner.count") { post PAGE, params: { name: "Ethan", birth_year: "2019" } }
    assert_redirected_to PAGE
  end

  test "a child's name with a NUL character is added without it" do
    at_sample_time do
      sign_in_as_lisa
      post PAGE, params: { name: "Eth\u0000an", birth_year: "2019" }
    end
    assert_redirected_to PAGE
    assert Learner.exists?(name: "Ethan")
  end

  test "a child's name sent as a list adds nobody and is not saved as its text" do
    at_sample_time do
      sign_in_as_lisa
      assert_no_difference("Learner.count") { post PAGE, params: { name: [ "a" ], birth_year: "2019" } }
    end
    assert_redirected_to "#{PAGE}#add-child"
  end

  test "Lisa sees Chloe with her age this year, and Chloe can't be removed" do
    at_sample_time do
      sign_in_as_lisa
      get PAGE
    end
    assert_response :ok
    assert_includes response.body, "Your children"
    assert_includes response.body, %(Chloe <span class="web-child-age">9 this year</span>)
    assert_includes response.body, %(<option value="2017" selected>2017</option>)
    assert_includes response.body, %(<option value="2026" >2026</option>)
    assert_includes response.body, %(<option value="2009" >2009</option>)
    assert_not_includes response.body, %(<option value="2008")
    assert_includes response.body, "Chloe has had a lesson or class booked, so Chloe stays on your list."
    assert_not_includes response.body, "Remove Chloe"
    assert_includes response.body, "Add a child"
  end

  test "Lisa adds a child, and can remove a child who has no lesson yet" do
    at_sample_time do
      sign_in_as_lisa
      assert_difference("Learner.count", 1) { post PAGE, params: { name: "Ethan", birth_year: "2019" } }
      assert_redirected_to PAGE
      follow_redirect!
      assert_includes response.body, "Ethan is added."
      assert_includes response.body, %(Ethan <span class="web-child-age">7 this year</span>)
      assert_includes response.body, "Remove Ethan"

      ethan = Learner.find_by!(name: "Ethan")
      assert_equal [ 2019, nil ], [ ethan.birth_year, ethan.user ]
      assert GuardianLink.exists?(parent: lisa, learner: ethan)

      assert_difference("Learner.count", -1) { post "#{PAGE}/#{ethan.id}/remove" }
      follow_redirect!
      assert_includes response.body, "Ethan is removed."
      assert_not_includes response.body, "Remove Ethan"
    end
  end

  test "a child without a birth year, or with a name already used, isn't added, and the page says why" do
    at_sample_time do
      sign_in_as_lisa
      assert_no_difference("Learner.count") { post PAGE, params: { name: "Ethan", birth_year: "" } }
      # Back to the form, which is under the list.
      assert_redirected_to "#{PAGE}#add-child"
      follow_redirect!
      assert_select "section #add-child"
      assert_includes response.body, "Choose Ethan&#39;s birth year."
      assert_includes response.body, %(value="Ethan")

      assert_no_difference("Learner.count") { post PAGE, params: { name: "chloe", birth_year: "2018" } }
      follow_redirect!
      assert_includes response.body, "You already have a child called Chloe."
      assert_includes response.body, %(<option value="2018" selected>2018</option>)
    end
  end

  test "Lisa changes Chloe's name and birth year" do
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/#{chloe.id}", params: { name: "Chloe Moh", birth_year: "2016" }
      assert_redirected_to PAGE
      follow_redirect!
      assert_includes response.body, "Chloe Moh is saved."
      assert_includes response.body, %(Chloe Moh <span class="web-child-age">10 this year</span>)

      post "#{PAGE}/#{chloe.id}", params: { name: "", birth_year: "2016" }
      assert_redirected_to "#{PAGE}#row-#{chloe.id}"
      follow_redirect!
      assert_select "#row-#{chloe.id} details[open]"
      assert_includes response.body, "Type your child&#39;s name, up to 80 characters."
    end
    assert_equal [ "Chloe Moh", 2016 ], chloe.reload.then { [ _1.name, _1.birth_year ] }
  end

  test "a page opened before Chloe's name was changed elsewhere keeps the new name when only the year is changed" do
    sign_in_as_lisa
    get "/account/children"
    form = css_select("form.web-kid-form[action$='#{chloe.id}']").first
    shown = form.css("input[name^=shown_]").to_h { [ _1["name"], _1["value"] ] }
    assert_equal({ "shown_name" => "Chloe", "shown_birth_year" => "2017" }, shown)
    chloe.update!(name: "Chloe Moh")

    post "/account/children/#{chloe.id}", params: { name: "Chloe", birth_year: "2016", **shown }
    assert_equal [ "Chloe Moh", 2016 ], chloe.reload.values_at(:name, :birth_year)
  end

  test "a name typed on a page opened before Chloe's name was changed elsewhere is refused with the name there is now, then saved" do
    sign_in_as_lisa
    chloe.update!(name: "Chloe Moh")
    typed = { name: "Chloe M", birth_year: "2017", shown_birth_year: "2017" }
    post "/account/children/#{chloe.id}", params: { **typed, shown_name: "Chloe" }
    assert_equal "Chloe Moh", chloe.reload.name
    follow_redirect!
    assert_includes response.body, "Nothing was done: somebody changed this, after you opened it. The name now: Chloe Moh."
    form = css_select("form.web-kid-form[action$='#{chloe.id}']").first
    assert_equal [ "Chloe M", "Chloe Moh" ], [ "input[name=name]", "input[name=shown_name]" ].map { form.at_css(_1)["value"] }

    # Seen by now; sent twice, the second is no change by somebody.
    2.times { post "/account/children/#{chloe.id}", params: { **typed, shown_name: "Chloe Moh" } }
    assert_equal "Chloe M is saved.", flash[:notice]
    assert_equal "Chloe M", chloe.reload.name
  end

  test "removing a child who has had a lesson is refused, and someone else's child is not found or removed" do
    at_sample_time do
      sign_in_as_lisa
      assert_no_difference("Learner.count") { post "#{PAGE}/#{chloe.id}/remove" }
      follow_redirect!
      assert_includes response.body, "Chloe has had a lesson or class booked, so Chloe can&#39;t be removed."

      post "#{PAGE}/#{learners(:marcus).id}", params: { name: "Mine", birth_year: "2016" }
      assert_response :not_found
      assert_select "h1", "This child isn't on your list"
      assert_select "main a.web-button[href='#{PAGE}']", "Your children"
      # Removing one leads to the list, in the same words whoever's it is, or if it never was.
      [ learners(:marcus).id, "no-such-child" ].each do |id|
        assert_no_difference("Learner.count") { post "#{PAGE}/#{id}/remove" }
        assert_redirected_to PAGE
        follow_redirect!
        assert_select ".web-notice", "That child isn't on your list."
      end
    end
    assert_equal "Marcus Tan", learners(:marcus).reload.name
  end

  test "each child is a row that opens on the change; removing asks first and says what happens" do
    at_sample_time do
      sign_in_as_lisa
      post PAGE, params: { name: "Ethan", birth_year: "2019" }
      get PAGE
    end
    assert_select "ul.web-rows-list > li > details.web-kid", 2
    assert_select "details.web-kid summary .web-kid-name", text: /Chloe/
    assert_select "details.web-kid label", text: "Name"
    assert_select "div[popover][role=dialog][autofocus][aria-labelledby] h2", "Remove Ethan?"
    assert_select "div[popover] p", "Ethan comes off your list."
    assert_select "div[popover] button[popovertargetaction=hide]", "Keep Ethan"
    assert_select "div[popover] form button.web-button-danger", "Remove Ethan"
  end

  test "a refused name is said under its field, which keeps what was typed and opens its row" do
    at_sample_time do
      sign_in_as_lisa
      post PAGE, params: { name: "chloe", birth_year: "2018" }
      follow_redirect!
      assert_select "#new-child-name[aria-invalid=true][aria-describedby=new-child-error][value=chloe]"
      assert_select "#new-child-error", "You already have a child called Chloe."

      post "#{PAGE}/#{chloe.id}", params: { name: "", birth_year: "2015" }
      follow_redirect!
    end
    id = "child-#{chloe.id}"
    assert_select "details.web-kid[open] ##{id}-name[aria-describedby=#{id}-error]"
    assert_select "##{id}-error", "Type your child's name, up to 80 characters."
    assert_select "##{id}-year option[selected]", "2015"
  end

  test "with no children yet, the page says so and how to add one" do
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse", whatsapp_number: "+6591239999")
    at_sample_time do
      post "/auth/password", params: { email: tom.email, password: "correct-horse", return_to: PAGE }
      get PAGE
    end
    assert_select ".web-empty", text: /You haven't added a child yet/
    assert_select ".web-empty", text: /Add one below, and you can then book lessons for them\./
    assert_select "#new-child-name"
  end

  test "a child added before birth years were asked shows that it is missing" do
    chloe.update!(birth_year: nil)
    at_sample_time do
      sign_in_as_lisa
      get PAGE
    end
    assert_includes response.body, "Birth year not given yet"
    assert_not_includes response.body, " selected>"
  end

  test "a child removed on another device as a link is asked for: the page says they aren't on the list" do
    at_sample_time do
      sign_in_as_lisa
      ethan = Children.add(lisa, name: "Ethan", birth_year: "2019", now: Time.current)
      links = ParentLinks.method(:create)
      removed_first = lambda do |user, child, now:|
        Children.remove(user, Learner.find(child.id))
        links.call(user, child, now: now)
      end
      ParentLinks.stub(:create, removed_first) { post "#{PAGE}/#{ethan.id}/parent_link" }
      assert_response :not_found
      assert_includes CGI.unescapeHTML(response.body), "This child isn't on your list"
    end
  end

  test "a refusal about one child opens that child's row alone, and says it there alone" do
    ethan = Children.add(lisa, name: "Ethan", birth_year: "2019", now: t("2026-12-12 08:45"))
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/#{ethan.id}", params: { name: "Chloe", birth_year: "2018" }
      follow_redirect!
    end
    assert_equal [ "row-#{ethan.id}" ], css_select("details.web-kid[open]").map { _1.parent["id"] }
    assert_select "#child-#{ethan.id}-error", "You already have a child called Chloe."
    assert_equal %w[Chloe Chloe], [ chloe, ethan ].map { css_select("#child-#{_1.id}-name").sole["value"] }
    assert_equal %w[2017 2018], [ chloe, ethan ].map { css_select("#child-#{_1.id}-year option[selected]").sole["value"] }
  end

  # Only years up to 17 back are offered to a new child.
  test "a child who has turned 18 keeps their birth year when only the name is changed" do
    chloe.update!(birth_year: 2007)
    at_sample_time do
      sign_in_as_lisa
      get PAGE
      year = css_select("#child-#{chloe.id}-year option[selected]").map { _1["value"] }
      assert_equal [ "2007" ], year
      post "#{PAGE}/#{chloe.id}", params: { name: "Chloe Moh", birth_year: year.sole, shown_name: "Chloe", shown_birth_year: "2007" }
      follow_redirect!
      assert_select ".web-notice", "Chloe Moh is saved."
    end
    assert_equal [ "Chloe Moh", 2007 ], chloe.reload.values_at(:name, :birth_year)
  end

  test "lessons moved from the old app: the page says they stay in the parent's name while one is still to come" do
    own = Learner.create!(user: lisa, name: "Lisa Moh")
    lesson = lessons(:chloe_dec_19)
    lesson.update_columns(learner_id: own.id, recurring_series_id: nil)
    says = "Lessons moved from the old HiCoach app stay in your name, also when they're for a child."
    at_sample_time do
      sign_in_as_lisa
      get PAGE
      assert_not_includes css_select(".web-head").text.squish, says
      V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: lesson.id)
      get PAGE
      assert_includes css_select(".web-head").text.squish, says
    end
  end
end
