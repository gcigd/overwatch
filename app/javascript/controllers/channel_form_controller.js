import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["submit"]
  static values = { pendingLabel: String }

  connect() {
    this.readyLabel = this.submitTarget.value
  }

  submit(event) {
    if (this.element.getAttribute("aria-busy") === "true") {
      event.preventDefault()
      return
    }

    this.element.setAttribute("aria-busy", "true")
    this.submitTarget.value = this.pendingLabelValue
    this.submitTarget.disabled = true
  }

  restore(event) {
    if (!event.persisted || this.element.getAttribute("aria-busy") !== "true") return

    this.element.removeAttribute("aria-busy")
    this.submitTarget.value = this.readyLabel
    this.submitTarget.disabled = false
  }
}
