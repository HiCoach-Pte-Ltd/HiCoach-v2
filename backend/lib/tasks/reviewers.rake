namespace :reviewers do
  # The App Store's and Google Play's reviewers need an email and password that work (docs/deploy/joshua-steps.md, O).
  # Makes one coach and one student with sample content, or puts both back as new; sends nothing to anyone. The import
  # wants an empty v2, so on cutover night run it again after v1:check.
  #   REVIEW_COACH_PASSWORD=... REVIEW_STUDENT_PASSWORD=... bin/rails reviewers:reset
  desc "Make, or put back as new, the two sign-ins for the app stores' reviewers"
  task reset: :environment do
    require Rails.root.join("db/seeds/reviewer_sign_ins")
    ReviewerSignIns.reset!(coach_password: ENV["REVIEW_COACH_PASSWORD"], student_password: ENV["REVIEW_STUDENT_PASSWORD"])
    puts "The reviewers' sign-ins are ready, with the passwords you set: #{ReviewerSignIns::COACH} and #{ReviewerSignIns::STUDENT}."
  rescue ReviewerSignIns::Refused => e
    abort e.message
  end
end
