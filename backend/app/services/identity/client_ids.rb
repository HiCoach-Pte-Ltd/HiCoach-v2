module Identity
  # The client ids tokens must be issued for, from a comma-separated environment variable.
  module ClientIds
    def self.for(env_name)
      ENV[env_name].to_s.split(",").map(&:strip).reject(&:empty?)
    end
  end
end
