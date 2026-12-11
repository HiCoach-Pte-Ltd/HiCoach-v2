class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  # While the v1 import runs, no record is saved, touched or destroyed the normal way: its callbacks
  # could move credit or tell someone (Import::V1::Quiet). Outside the import these do nothing.
  before_save { Import::V1::Quiet.refuse!("save a #{self.class.name} with its callbacks") }
  after_touch { Import::V1::Quiet.refuse!("touch a #{self.class.name} with its callbacks") }
  before_destroy { Import::V1::Quiet.refuse!("destroy a #{self.class.name} with its callbacks") }
end
