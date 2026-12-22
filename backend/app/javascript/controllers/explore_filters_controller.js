import { Controller } from "@hotwired/stimulus"

// Find a coach's filters (web/explore/show). The sport box narrows the list of sports as letters are
// typed, on the page: nothing typed is sent to the server or to Google. The tags show once a sport is
// picked. Sending leaves out what is empty, so the address reads /explore?sport=tennis&area=tampines.
// Without JavaScript the box stays hidden and the form is sent as it is.
export default class extends Controller {
  static targets = ["search", "option", "status", "tags"]

  connect() {
    this.searchTarget.hidden = false
    this.picked()
  }

  // Only the sports whose name has the letters typed; "Any sport" only while the box is empty. The sport
  // picked stays shown, so what is sent is always on screen.
  narrow() {
    const typed = this.searchTarget.value.trim().toLowerCase()
    let left = 0
    this.optionTargets.forEach((option) => {
      const name = option.dataset.name
      const shown = typed === "" || (name !== "" && name.includes(typed))
      option.hidden = !shown && !option.querySelector("input").checked
      if (shown && name !== "") left += 1
    })
    this.statusTarget.textContent = typed !== "" && left === 0 ? this.statusTarget.dataset.none : ""
  }

  // Enter in the box picks the one sport left and shows its coaches; it never sends the box itself.
  enter(event) {
    event.preventDefault()
    const typed = this.searchTarget.value.trim().toLowerCase()
    const left = this.optionTargets.filter((option) => option.dataset.name !== "" && option.dataset.name.includes(typed))
    if (left.length !== 1) return

    left[0].querySelector("input").checked = true
    this.picked()
    this.element.requestSubmit()
  }

  // With "Any sport" the tags are hidden and switched off, so they aren't sent.
  picked() {
    const sport = this.element.querySelector('input[name="sport"]:checked')
    const on = Boolean(sport && sport.value)
    this.tagsTarget.hidden = !on
    this.tagsTarget.disabled = !on
  }

  send(event) {
    event.preventDefault()
    const query = new URLSearchParams()
    new FormData(this.element).forEach((value, name) => { if (value !== "") query.append(name, value) })
    // The form's address ends in #explore-coaches, which stays after the filters.
    const address = new URL(this.element.action)
    address.search = query
    window.location.assign(address)
  }
}
