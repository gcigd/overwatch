import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["button", "countdown", "status"]
  static values = { waitSeconds: Number, ready: String }

  connect() {
    this.deadline = performance.now() + this.waitSecondsValue * 1000
    this.updateCountdown()
  }

  disconnect() {
    window.clearTimeout(this.timer)
  }

  updateCountdown() {
    const remaining = this.deadline - performance.now()
    const seconds = Math.ceil(remaining / 1000)
    const waiting = seconds > 0
    this.buttonTarget.disabled = waiting
    this.countdownTarget.hidden = !waiting
    if (!waiting) {
      this.statusTarget.textContent = this.readyValue
      return
    }

    const minutes = Math.floor(seconds / 60)
    const secondsInMinute = String(seconds % 60).padStart(2, "0")
    this.countdownTarget.textContent = `(${minutes}:${secondsInMinute})`
    this.timer = window.setTimeout(() => this.updateCountdown(), remaining - (seconds - 1) * 1000)
  }
}
