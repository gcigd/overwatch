import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["countdown"]
  static values = { wait: Number }

  connect() {
    this.deadline ??= Date.now() + this.waitValue
    this.updateCountdown()
  }

  disconnect() {
    window.clearTimeout(this.timer)
  }

  updateCountdown() {
    const remaining = this.deadline - Date.now()
    const seconds = Math.ceil(remaining / 1000)
    const waiting = seconds > 0
    this.element.disabled = waiting
    this.countdownTarget.hidden = !waiting
    if (!waiting) return

    const minutes = Math.floor(seconds / 60)
    const secondsInMinute = String(seconds % 60).padStart(2, "0")
    this.countdownTarget.textContent = `(${minutes}:${secondsInMinute})`
    this.timer = window.setTimeout(() => this.updateCountdown(), remaining - (seconds - 1) * 1000)
  }
}
