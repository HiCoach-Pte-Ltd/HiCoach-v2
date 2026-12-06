namespace :dev do
  # Development only: plays the student's answer to the coach's waiting reschedule request on a
  # lesson, as the payer, through Reschedules::Answer (the student side is not built yet).
  #   bin/rails "dev:answer_reschedule[LESSON_ID,accept]"   (or decline)
  desc "Development only: answer the coach's waiting reschedule request on a lesson as the student"
  task :answer_reschedule, %i[lesson_id answer] => :environment do |_task, args|
    raise "dev:answer_reschedule only runs in development." unless Rails.env.development?

    accept = { "accept" => true, "decline" => false }.fetch(args[:answer].to_s) do
      raise ArgumentError, "answer must be accept or decline, got #{args[:answer].inspect}"
    end
    lesson = Lesson.find(args[:lesson_id])
    request = lesson.reschedule_requests.find_by!(status: "waiting", requested_by: lesson.coach_profile.user)
    Reschedules::Answer.new(request, by: lesson.payer, accept: accept, now: Time.current).call
    puts "#{lesson.payer.name} #{accept ? 'accepted' : 'declined'} #{Copy.day_time(request.new_starts_at)}."
  end
end
