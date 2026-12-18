import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["trigger", "status", "manual", "address"]
  static values = { origin: String, path: String, copied: String }

  get origin() {
    if (this.hasOriginValue) {
      try {
        return new URL(this.originValue).origin
      } catch {
        // Browsers reject some origins Ruby accepts, such as an out-of-range port.
      }
    }
    return window.location.origin
  }

  async copy() {
    this.reset()
    const attempt = Symbol()
    this.attempt = attempt
    const address = this.origin + this.pathValue
    const offerManualCopy = () => {
      if (this.attempt !== attempt) return
      this.reset()
      this.manualTarget.hidden = false
      this.addressTarget.value = address
      if (document.activeElement === this.triggerTarget) {
        this.addressTarget.focus()
        this.addressTarget.select()
      }
    }

    // Start writing during the click, before the menu closes or moves focus.
    this.timer = window.setTimeout(offerManualCopy, 2000)
    try {
      await navigator.clipboard.writeText(address)
    } catch {
      // A missing API can throw synchronously, before the menu restores focus.
      queueMicrotask(offerManualCopy)
      return
    }

    if (this.attempt !== attempt) return
    window.clearTimeout(this.timer)
    this.statusTarget.textContent = this.copiedValue
    this.timer = window.setTimeout(() => this.reset(), 3000)
  }

  reset() {
    this.attempt = null
    window.clearTimeout(this.timer)
    this.statusTarget.textContent = ""
    this.manualTarget.hidden = true
  }

  disconnect() {
    this.attempt = null
    window.clearTimeout(this.timer)
  }
}
