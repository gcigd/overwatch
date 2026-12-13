import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["consent", "submit"]

  connect() {
    if (this.hasConsentTarget) this.updateSubmit()
  }

  update(event) {
    if (!this.hasConsentTarget) return

    if (event.target !== this.consentTarget) this.consentTarget.checked = false
    this.updateSubmit()
  }

  updateSubmit() {
    this.submitTarget.disabled = !this.consentTarget.checked || this.element.getAttribute("aria-busy") === "true"
  }
}
