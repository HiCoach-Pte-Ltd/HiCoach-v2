module Web
  # The file that shows Apple this address is HiCoach's (docs/deploy/staging.md, "Apple Pay"). Airwallex gives it out,
  # it isn't a secret, and it is kept in the repository; until it is there the address answers "not found".
  class ApplePayController < ActionController::Base
    class_attribute :file, default: Rails.root.join("config/apple_pay_domain_file")

    def domain_file
      return head :not_found unless file.exist?

      send_file file, type: "application/octet-stream", disposition: "inline"
    end
  end
end
