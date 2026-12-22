# Lisa gave up Chloe's place in a class late, so she pays for it, held on her card; then Tom, Chloe's other
# parent, tries to take the place back (spec, "Paying for a class"). His try needs a row of its own: hers stays
# hers until Chloe is in the class again. So a student can have more than one row in a class, but never more
# than one place they are in with.
class LetTwoParentsHaveAClassPlace < ActiveRecord::Migration[8.1]
  def change
    remove_index :group_class_places, %i[group_class_id learner_id], unique: true, name: "index_group_class_places_on_group_class_id_and_learner_id"
    add_index :group_class_places, %i[group_class_id learner_id], unique: true, where: "status = 'confirmed'",
                                                                  name: "index_group_class_places_on_learner_in_class"
  end
end
