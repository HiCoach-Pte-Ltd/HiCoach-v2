module Coach
  # The package links a coach has sent (spec, "Payment links"): those not bought yet, newest first,
  # then the latest that were bought. A link the coach cancelled, or whose package they deleted
  # before anyone bought through it, is gone from the list. A link a student made for themself on the coach's
  # booking page (PackageLinks::Offered) was never sent: it is listed once it is bought.
  class PackageLinks
    WAITING_SHOWN = 30
    BOUGHT_SHOWN = 10

    def initialize(coach_profile, now: Time.current)
      @coach = coach_profile
      @now = now
    end

    def call
      links = @coach.package_links.where(cancelled_at: nil).includes(:learner, :payer, :coach_profile, package: :sport, package_purchases: %i[payer promo_code])
                    .order(created_at: :desc, id: :desc).to_a
      waiting, bought = links.partition { !_1.bought? }
      waiting.reject! { _1.package.status == "deleted" || _1.from_booking_page }
      (waiting.first(WAITING_SHOWN) + bought.sort_by { _1.purchase.paid_at }.reverse.first(BOUGHT_SHOWN)).map { shown(_1) }
    end

    # {package_id, student: {new: true} or {learner_id, payer_id}}. Returns the link, with how to share it.
    def create!(params)
      shown(::PackageLinks::Create.new(@coach, params).call)
    end

    # Cancelling: the link closes for good. One already bought through can't be cancelled.
    def cancel!(id)
      CoachLock.with(@coach) do
        # Cancelled already (a second press after a lost answer): nothing more to do.
        next if @coach.package_links.where.not(cancelled_at: nil).exists?(id: id.to_s)

        link = @coach.package_links.find_by(id: id.to_s, cancelled_at: nil) ||
               raise(::Requests::Refused.new("not_found", "That isn't one of your package links."))
        raise ::Requests::Refused.new("package_link_bought", Copy.refusal("package_link_bought")) if link.bought?

        link.update!(cancelled_at: @now)
      end
    end

    private

    # status: "waiting" (can be bought), "paused" (closed while its package is paused, or while HiCoach's fee is
    # more than its price) or "bought".
    def shown(link)
      purchase = link.purchase
      status = "bought" if purchase
      status ||= link.package.on_sale? ? "waiting" : "paused"
      student = sent_to(link) || (purchase || link).payer&.name
      { id: link.id, package_id: link.package_id,
        title: Copy.package_title(purchase&.hours || link.package.hours, link.package.sport.name),
        student: student || "New student",
        status: status, line: line(link, purchase, status, at: student.nil?),
        share: (::PackageLinks::Share.call(link) unless purchase) }
    end

    # "Lisa Moh, for Chloe", or the name alone for a student with their own login; nil for a new student.
    def sent_to(link)
      return unless link.learner
      return link.learner.name if link.payer.nil? || link.learner.user_id == link.payer_id

      "#{link.payer.name}, for #{link.learner.name}"
    end

    # at: the time too, which tells apart the links sent to somebody new on one day.
    def line(link, purchase, status, at:)
      sent = [ sent_on(link), (Copy.time(link.created_at) if at) ].compact.join(", ")
      case status
      when "bought"
        # With the coach's promo code: "Bought Sat 12 Dec for S$915. Lisa used your code SUMMER10: S$40 off."
        code = purchase.promo_code
        used = ". #{Copy.promo_used(purchase.payer.name, code.code, purchase.promo_off_cents)}" if code
        "Bought #{Copy.past_day(purchase.paid_at, @now)} for #{Copy.money(purchase.due_cents)}#{used}"
      when "paused"
        why = link.package.active? ? "until you raise the package's price" : "while the package is paused"
        "#{sent} · closed #{why}"
      else "#{sent} · not bought yet"
      end
    end

    # A link for a payer and no student is the one HiCoach made when their package didn't renew (Packages::Renew). The
    # coach isn't told why, as they aren't told that it renews (LessonCredit).
    def sent_on(link)
      day = Copy.past_day(link.created_at, @now)
      link.payer_id && link.learner_id.nil? ? "Sent by HiCoach #{day}" : "Sent #{day}"
    end
  end
end
