module Student
  module App
    # The app's Find a coach screen (slice 11, piece 8; spec, "Find a coach, 14 Dec 2026"): what
    # hicoach.app/explore shows (Web::ExploreController), as JSON, with the same services and words. Who is
    # listed, the order, the distances and every line of a card are Explore::Search's; the app shows them as
    # given. A value that isn't on the screen's lists is left out, never an error, as on hicoach.app.
    class FindCoach
      def initialize(user, sport:, tags:, area:, page:, now:)
        @user = user
        @now = now
        @sports = Explore::Sports.call(now: now)
        @sport = @sports.find { _1.key == sport.to_s }
        # The tags narrow only once a sport is picked (spec, "Student web app").
        @tags = @sport ? CoachProfile::TAGS.keys & Array(tags).grep(String) : []
        @area = Explore::Areas.find(area)
        @result = Explore::Search.call(sport: @sport&.key, tags: @tags, area: @area&.key, page: page, now: now)
      end

      def call
        { title: Explore::Words::TITLE, line: Explore::Words::LINE, banner: Explore::Banner.call(now: @now)&.to_h,
          sport_label: Explore::Words::SPORT, sport: @sport&.key,
          sports: [ { key: nil, name: Explore::Words::ANY_SPORT } ] + @sports.map { { key: _1.key, name: _1.name } },
          tags_label: Explore::Words::TAGS, tags_hint: Explore::Words::TAGS_HINT, tags: tags,
          area_label: Explore::Words::AREA, area_hint: Explore::Words::AREA_HINT, area: @area&.key,
          areas: [ { key: nil, name: Explore::Words::ANYWHERE } ] + Explore::Areas::LIST.map { { key: _1.key, name: _1.name } },
          favourites_heading: Favourites::SECTION, favourites: favourites,
          coaches_heading: Explore::Words::COACHES, coaches: cards(@result.cards),
          page: @result.page, next_page: (@result.page + 1 if @result.more), more_label: Explore::Words::MORE,
          empty: empty,
          classes_heading: Explore::Words::CLASSES, classes: classes, classes_empty: Explore::Words::NO_CLASSES }
      end

      private

      # The "Anyone" classes for the sport picked, on the first page only (Explore::Classes; slice 11, piece 9).
      # web_url is the class's hicoach.app page (/g/<code>), which the app opens in the browser, as it opens a class
      # link: the app's class screen is for a class the family is in.
      def classes
        return [] unless @result.page == 1

        Explore::Classes.call(@user, sport: @sport&.key, area: @area&.key, now: @now).map do |row|
          item = row.item
          { title: item.title, when_line: item.when_line, coach_line: row.coach_line, location_name: item.location_name,
            distance_line: row.distance_line, places_line: item.places_line, price_line: item.price_line,
            first_line: item.first_line, web_url: WebAddress.url(item.path.delete_prefix("/")) }
        end
      end

      # The six tags once a sport is picked, each with whether it is ticked; [] before.
      def tags
        return [] unless @sport

        CoachProfile::TAGS.map { |key, label| { key: key, label: label, picked: @tags.include?(key) } }
      end

      # Every favourite that can be booked, whatever the sport and tags, on the first page only (Favourites::For).
      def favourites
        return [] unless @result.page == 1

        cards(Explore::Search.cards(Favourites::For.coaches(@user), area: @area&.key, now: @now))
      end

      # What shows in place of the cards when there are none: with tags ticked, the way to clear them.
      def empty
        return if @result.cards.any?

        @tags.any? ? { line: Explore::Words::NO_MATCH, clear_tags_label: Explore::Words::CLEAR_TAGS } : { line: Explore::Words::NONE_YET, clear_tags_label: nil }
      end

      def cards(cards)
        @favourite_ids ||= Favourites.coach_ids(@user)
        @own_coach_id ||= @user.coach_profile&.id
        cards.map { card(_1) }
      end

      # favourite and heart_label are nil on the login's own card, which has no heart, as on hicoach.app.
      def card(card)
        rating = card.rating
        on = @favourite_ids.include?(card.coach_id) unless card.coach_id == @own_coach_id
        { slug: card.slug, name: card.name, photo_url: card.photo_link,
          badge: ({ label: Explore::Search::VERIFIED, spoken: Explore::Search::VERIFIED_SPOKEN } if card.verified),
          rating: { line: rating.line, spoken: rating.spoken, average: rating.average_text, count: rating.count },
          sport_lines: card.sport_lines, distance_line: card.distance_line, tags: card.tags.map { _1[:label] },
          favourite: on, heart_label: (Favourites.heart_label(card.name, on) unless on.nil?) }
      end
    end
  end
end
