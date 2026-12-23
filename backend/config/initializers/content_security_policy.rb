# What a page may do, told to the browser on every page. Only the part that no page of HiCoach's needs an exception from:
# no old plug-ins, no other address for the page's own links, and no other site may show the page inside its own.
#
# shortcut: which scripts may run isn't limited. When to do it: once the pages' own scripts and the questions before a
# press (onsubmit="return confirm(...)") are out of the pages, because a policy would switch those questions off without
# a word, and once Airwallex's, Google's and Apple's scripts were tried under it on the test site.
Rails.application.config.content_security_policy do |policy|
  policy.object_src :none
  policy.base_uri :self
  policy.frame_ancestors :self
end
