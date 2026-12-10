# One opening of a coach's booking page (spec, "Coach insights": a profile view). One person opening it
# 5 times is 5 views from 1 person. The coach's own visits and the programs that read a link to show a
# preview of it (WhatsApp, search engines) aren't recorded.
class BookingPageView < ApplicationRecord
  PROGRAMS = /bot|crawl|spider|preview|whatsapp|facebookexternalhit|curl|wget|monitor/i

  belongs_to :coach_profile

  def self.program?(user_agent) = user_agent.blank? || PROGRAMS.match?(user_agent)
end
