module Student
  module App
    # "Your children" as the app shows it (piece A9; spec, "Parents and children"): hicoach.app's page
    # (ChildrenPage), every sentence and label as it writes them. Each child has what the login may do with it:
    # change it, remove it (or the sentence why not), remove the parents who joined through the login's link,
    # and "Add another parent" or the link still open.
    class ChildrenScreen
      def initialize(user, now:)
        @page = ChildrenPage.new(user, now: now)
      end

      def call
        children = @page.children
        { title: @page.title, intro: @page.intro, none_line: (@page.none_line if children.empty?),
          none_hint: (@page.none_hint if children.empty?),
          children: children.map { child(_1) }, years: @page.years, name_max: @page.name_max,
          words: { name: @page.name_label, birth_year: @page.year_label, year_prompt: @page.year_prompt, save: @page.save_label,
                   add_title: @page.add_title, new_name: @page.new_name_label, add: @page.add_label },
          web_url: WebAddress.url(ChildrenPage::PATH.delete_prefix("/")) }
      end

      # The open link of that child, as "Add another parent" shows it, or nil.
      def link(child_id) = invite(@page.children.find { _1.id == child_id }&.invite)

      private

      def child(row)
        removable = row.others.index_by(&:id)
        { id: row.id, name: row.name, birth_year: row.birth_year, age_line: row.age_line, years: row.years, editable: row.editable,
          removable: row.removable, remove_label: (@page.remove_label(row) if row.removable),
          remove_line: (@page.remove_lines(row).join(" ") if row.removable),
          kept_line: (@page.kept_line(row) unless row.removable), parents_line: row.parents_line,
          parents: row.parents.map { parent(_1, row, removable[_1.id]) },
          add_parent: ({ label: @page.add_parent_label, hint: @page.add_parent_hint(row) } if row.invite_path && !row.invite),
          full_line: (row.full_line unless row.invite), invite: invite(row.invite) }
      end

      # `other` is set for a parent this login may remove.
      def parent(parent, row, other)
        { id: parent.id, name: parent.name, removable: !other.nil?, remove_label: other&.label,
          remove_line: (@page.remove_parent_lines(parent, row).join(" ") if other) }
      end

      def invite(invite)
        return unless invite

        { line: invite.line, url: invite.url, shown: invite.shown, expires_at: invite.expires_at.in_time_zone.iso8601,
          whatsapp_url: invite.whatsapp_url, send_label: @page.send_label }
      end
    end
  end
end
