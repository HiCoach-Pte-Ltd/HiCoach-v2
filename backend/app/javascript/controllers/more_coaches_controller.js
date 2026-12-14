import { Controller } from "@hotwired/stimulus"

// "Show more coaches" on Find a coach (web/explore/show): the next 20 cards are added under the ones
// shown, and the keyboard moves to the first of them. If they can't be fetched (no connection, too many
// requests), the link opens the next page itself, which says what went wrong. Without JavaScript it is a
// plain link to the next page.
export default class extends Controller {
  static targets = ["list", "more", "status"]

  async load(event) {
    event.preventDefault()
    const link = event.currentTarget
    if (link.getAttribute("aria-disabled") === "true") return

    const words = link.textContent
    link.setAttribute("aria-disabled", "true")
    link.textContent = link.dataset.loading
    try {
      const response = await fetch(link.href, { headers: { Accept: "text/html" }, credentials: "same-origin" })
      // Redirected: the list changed since (a new day's order, a coach gone), so the plain page is opened.
      if (!response.ok || response.redirected) throw new Error(`status ${response.status}`)

      const page = new DOMParser().parseFromString(await response.text(), "text/html")
      const cards = Array.from(page.querySelectorAll('[data-more-coaches-target="list"] > li'))
      const next = page.querySelector('[data-more-coaches-target="more"]')
      if (cards.length === 0) throw new Error("no cards")

      this.listTarget.append(...cards)
      if (next) {
        link.href = next.getAttribute("href")
        link.textContent = words
        link.removeAttribute("aria-disabled")
      } else {
        link.remove()
      }
      this.statusTarget.textContent = this.statusTarget.dataset.shown
      cards[0].querySelector("a")?.focus()
    } catch {
      window.location.assign(link.href)
    }
  }
}
