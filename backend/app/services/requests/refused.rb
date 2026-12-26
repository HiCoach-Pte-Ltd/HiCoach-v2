module Requests
  # The one refusal every coach journey service raises: a code from docs/api/README.md and a
  # sentence to show. Controllers answer 409, or 422 when the input itself is not allowed.
  class Refused < StandardError
    INVALID_INPUT_CODES = %w[slot_not_offered invalid_reason invalid_scope invalid_amount invalid_date invalid_time reason_needed
                             one_time_for_series pick_a_time link_time link_length link_sport link_student link_place
                             link_court charge_distance text_too_long address_format invite_name invite_mobile link_name
                             link_place_needed sport_unknown sport_name invalid_rate invalid_setting invalid_hours
                             too_many_times media_kind media_type media_size link_rate price_lower price_applies_to price_series rise_date
                             class_capacity class_minimum class_rates usual_class_rates class_place class_text class_who class_name class_way
                             class_ends_on class_scope class_hide_student invalid_message invalid_report place_pick detail_needs_place
                             book_sport book_court book_who book_times book_length book_overlap book_custom_time book_class_size book_class_place
                             package_sport package_hours package_price package_expiry package_payout package_status
                             package_fixed package_discount
                             promo_word promo_taken promo_discount promo_weekly promo_uses promo_day promo_flag
                             promo_code promo_class promo_no_card
                             child_name child_birth_year child_twice
                             bank_unknown bank_account_number bank_account_name bank_account_refused
                             calendar_pick disagree_text file_type file_size file_count id_sides
                             invalid_device invalid_phone_calendar review_stars review_words review_reason close_word].freeze

    attr_reader :code

    def initialize(code, message)
      @code = code
      super(message)
    end

    def http_status
      INVALID_INPUT_CODES.include?(code) ? 422 : 409
    end
  end
end
