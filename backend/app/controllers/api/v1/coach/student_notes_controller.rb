module Api
  module V1
    module Coach
      # The coach's one private note about a student, on the student's page. Only that coach sees it.
      class StudentNotesController < CoachController
        # PUT /api/v1/coach/students/:student_id/note {text, shown}: saves the note, or removes it when the
        # text is blank. Answers { note: {text, saved_on} | null }. Without a text at all nothing changes.
        # shown: the note the screen showed, "" for none. When it reads otherwise by now (another phone), nothing is
        # saved: 409 note_changed, with the note there is. An older app doesn't send it, and saves.
        def update
          learner_id = params[:student_id]
          return render_error(:not_found, "not_found", Copy.refusal("student_not_found")) unless coach_profile.coach_students.exists?(learner_id: learner_id)

          return render_error(:bad_request, "bad_request", "A required parameter is missing.") if text_param(:text).nil?

          text = text_param(:text).to_s.strip
          if text.length > StudentNote::MAX_LENGTH
            return render_error(:unprocessable_entity, "note_too_long", "Keep the note under 2,000 characters.")
          end

          note, saved = save_note(learner_id, text)
          note = ::Coach::StudentPage.note_json(note, now: Time.current)
          return render json: { note: note } if saved

          render json: { error: { code: "note_changed", message: Copy.changed_since("you", "on another phone or computer"), note: note } },
                 status: :conflict
        end

        private

        # The note as it is now, or nil with none, and whether it was saved. One save at a time for a coach, so first saves from
        # two devices at once don't both try to add the student's one note.
        def save_note(learner_id, text)
          coach_profile.with_lock do
            note = coach_profile.student_notes.find_or_initialize_by(learner_id: learner_id)
            now, shown = note.body.to_s.strip, text_param(:shown)&.strip
            next [ (note if note.persisted?), false ] unless shown.nil? || [ shown, text ].include?(now)

            if text.empty?
              note.destroy if note.persisted?
              [ nil, true ]
            else
              [ note.tap { _1.update!(body: text) }, true ]
            end
          end
        end
      end
    end
  end
end
