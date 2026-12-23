# Every place where a question to the database is asked inside a transaction, with code between the two that rescues its error and
# goes on: there a failure would be swallowed, and the COMMIT would quietly throw everything away.
require "prism"
module Risk
  WIDE = /\A(StandardError|Exception|ActiveRecord::(ActiveRecordError|StatementInvalid|StatementTimeout|QueryCanceled|Deadlocked|ConnectionFailed|QueryAborted|TransactionRollbackError))\z/
  class Finder < Prism::Visitor
    attr_reader :found
    def initialize = (@found = []; super)
    def visit_begin_node(n)
      r = n.rescue_clause
      while r
        wide = r.exceptions.empty? || r.exceptions.any? { _1.slice.match?(WIDE) || _1.is_a?(Prism::SplatNode) }
        last = r.statements&.body&.last
        raises = last.is_a?(Prism::CallNode) && last.name == :raise && last.receiver.nil?
        if wide && !raises && n.statements then @found << (n.statements.location.start_line..n.statements.location.end_line) end
        r = r.subsequent
      end
      super
    end
    def visit_rescue_modifier_node(n) = (@found << (n.location.start_line..n.location.end_line); super)
  end
  ROOT = Dir.pwd + "/"
  RANGES = Dir["#{ROOT}{app,lib,config}/**/*.rb"].reject { _1.include?("import/v1") }.to_h { |f| [ f, Finder.new.tap { |v| v.visit(Prism.parse_file(f).value) }.found ] }.reject { _2.empty? }
  SEEN = Hash.new(0)
  # The rescuing line around this question, or nil.
  def self.at
    path = []
    caller_locations(2).each do |l|
      return nil if l.label.to_s.include?("within_new_transaction")
      f = l.absolute_path.to_s
      next unless f.start_with?(ROOT)
      path << "#{f.delete_prefix(ROOT)}:#{l.lineno}"
      if RANGES[f]&.any? { _1.cover?(l.lineno) }
        k = "#{path.last} (asked at #{path.first})"
        SEEN[k] += 1
        return k
      end
    end
    nil
  end
end
