import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["button", "status"]
  static values = { wait: Number, ready: String }

  connect() {
    this.deadline ??= performance.now() + this.waitValue
    const remaining = this.deadline - performance.now()
    if (remaining <= 0) {
      this.enable()
      return
    }

    this.buttonTarget.disabled = true
    this.timer = window.setTimeout(() => this.enable(), remaining)
  }

  disconnect() {
    window.clearTimeout(this.timer)
  }

  enable() {
    this.buttonTarget.disabled = false
    this.statusTarget.textContent = this.readyValue
  }
}
