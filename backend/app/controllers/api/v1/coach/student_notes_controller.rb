module Api
  module V1
    module Coach
      # The coach's one private note about a student, on the student's page. Only that coach sees it.
      class StudentNotesController < CoachController
        # PUT /api/v1/coach/students/:student_id/note {text}: saves the note, or removes it when the
        # text is blank. Answers { note: {text, saved_on} | null }.
        def update
          learner_id = params[:student_id]
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless coach_profile.coach_students.exists?(learner_id: learner_id)

          text = params[:text].to_s.strip
          if text.length > StudentNote::MAX_LENGTH
            return render_error(:unprocessable_entity, "note_too_long", "Keep the note under 2,000 characters.")
          end

          note = coach_profile.student_notes.find_or_initialize_by(learner_id: learner_id)
          if text.empty?
            note.destroy if note.persisted?
            return render json: { note: nil }
          end

          note.update!(body: text)
          render json: { note: ::Coach::StudentPage.note_json(note, now: Time.current) }
        end
      end
    end
  end
end
