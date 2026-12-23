module Api
  module V1
    module Coach
      # The coach's one private note about a student, on the student's page. Only that coach sees it.
      class StudentNotesController < CoachController
        # PUT /api/v1/coach/students/:student_id/note {text}: saves the note, or removes it when the
        # text is blank. Answers { note: {text, saved_on} | null }. Without a text at all nothing changes.
        def update
          learner_id = params[:student_id]
          return render_error(:not_found, "not_found", Copy.refusal("student_not_found")) unless coach_profile.coach_students.exists?(learner_id: learner_id)

          return render_error(:bad_request, "bad_request", "A required parameter is missing.") if text_param(:text).nil?

          text = text_param(:text).to_s.strip
          if text.length > StudentNote::MAX_LENGTH
            return render_error(:unprocessable_entity, "note_too_long", "Keep the note under 2,000 characters.")
          end

          note = save_note(learner_id, text)
          render json: { note: ::Coach::StudentPage.note_json(note, now: Time.current) }
        end

        private

        # The saved note, or nil once removed. One save at a time for a coach, so first saves from
        # two devices at once don't both try to add the student's one note.
        def save_note(learner_id, text)
          coach_profile.with_lock do
            note = coach_profile.student_notes.find_or_initialize_by(learner_id: learner_id)
            if text.empty?
              note.destroy if note.persisted?
              nil
            else
              note.tap { _1.update!(body: text) }
            end
          end
        end
      end
    end
  end
end
