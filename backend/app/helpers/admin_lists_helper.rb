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
end
