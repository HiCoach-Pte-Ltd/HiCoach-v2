# Lists of the admin panel that stop at a number of rows.
module AdminListsHelper
  # "The newest 100 of 6,214 are shown. Search to find someone else.", so staff never take a part for the whole. Nothing
  # when the list holds every row. list: the relation shown, with its limit; which: "newest", "last" ...; more: how to
  # reach the rest.
  def cut_short(list, which, more = nil)
    return if list.limit_value.nil? || list.size < list.limit_value

    all = list.unscope(:limit, :order, :includes).count
    return if all == list.size

    tag.p safe_join([ "The #{which} #{list.size} of #{number_with_delimiter(all)} are shown.", more ].compact, " "), class: "admin-hint"
  end

  # "101 to 200 of 1,204. Newer · Older" under a list that comes a page at a time (BaseController#in_pages). Nothing when
  # it is all on one page. The block gives a page's address.
  def page_links(list)
    count = list.unscope(:limit, :offset, :order, :includes).count
    return if count <= list.limit_value

    page = list.offset_value / list.limit_value + 1
    more = [ (link_to("Newer", yield(page - 1), rel: "prev") if page > 1),
             (link_to("Older", yield(page + 1), rel: "next") if list.offset_value + list.size < count) ]
    range = "#{number_with_delimiter(list.offset_value + 1)} to #{number_with_delimiter(list.offset_value + list.size)}"
    tag.p safe_join([ "#{range} of #{number_with_delimiter(count)}. ", safe_join(more.compact, " · ") ]), class: "admin-hint"
  end
end
