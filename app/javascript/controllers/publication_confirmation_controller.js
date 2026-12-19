import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["consent", "submit", "warning"]

  connect() {
    if (this.hasConsentTarget) this.updateSubmit()
  }

  update(event) {
    if (!this.hasConsentTarget) return

    if (event.target !== this.consentTarget) this.warningTarget.remove()
    this.updateSubmit()
  }

  updateSubmit() {
    this.submitTarget.disabled = (this.hasConsentTarget && !this.consentTarget.checked) ||
      this.element.getAttribute("aria-busy") === "true"
  }
}
