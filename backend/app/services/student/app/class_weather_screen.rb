module Student
  module App
    # Reporting weather on a group class in the app: hicoach.app/home/classes/<place id>/weather (ClassWeatherPage),
    # with the parts of a lesson's (WeatherScreen). id is the class's.
    class ClassWeatherScreen
      def initialize(place, user, now:)
        @page = ClassWeatherPage.new(place, now: now)
        @top = ClassNoShowScreen.new(place, user, now: now).call.slice(:id, :when, :about, :who, :coach)
      end

      def call
        { **@top, title: @page.title, before_start: @page.before_start?, intro_lines: @page.intro_lines,
          choices: @page.choices.map { { value: _1.value, label: _1.label } }, button: @page.button, back_label: @page.keep_label }
      end
    end
  end
end
