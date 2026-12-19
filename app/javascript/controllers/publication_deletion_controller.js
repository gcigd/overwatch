import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["dialog", "cancel"]

  open() {
    // The menu has already restored focus to its trigger, where the dialog will return it.
    this.dialogTarget.showModal()
  }

  cancel(event) {
    event.preventDefault()
    if (!this.cancelTarget.disabled) this.dialogTarget.close()
  }

  pending() {
    this.cancelTarget.disabled = true
  }

  reset() {
    this.dialogTarget.close()
    this.cancelTarget.disabled = false
  }
}
