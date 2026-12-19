import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["trigger", "panel"]

  connect() {
    this.element.hidden = false
  }

  get items() {
    return Array.from(this.panelTarget.querySelectorAll("a[href], button:enabled, [tabindex='-1']"))
  }

  toggle() {
    if (this.panelTarget.hidden) this.open()
    else this.close()
  }

  open(index = 0) {
    this.panelTarget.hidden = false
    this.triggerTarget.setAttribute("aria-expanded", "true")
    this.dispatch("open")
    this.items.at(index)?.focus()
  }

  hide() {
    this.panelTarget.hidden = true
    this.triggerTarget.setAttribute("aria-expanded", "false")
  }

  close() {
    this.hide()
    this.triggerTarget.focus()
  }

  preserveMenuFocus(event) {
    // Safari can move focus outside on mousedown and dismiss the menu before click.
    if (!this.panelTarget.hidden && event.button === 0 && event.target.closest("a[href], button")) {
      event.preventDefault()
    }
  }

  dismiss(event) {
    if (!this.panelTarget.hidden && !this.element.contains(event.target)) this.hide()
  }

  navigate(event) {
    if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return

    const key = event.key
    if (this.panelTarget.hidden) {
      if (key !== "ArrowDown" && key !== "ArrowUp") return
      event.preventDefault()
      this.open(key === "ArrowUp" ? -1 : 0)
      return
    }

    if (key === "Escape") {
      event.preventDefault()
      this.close()
      return
    }

    const items = this.items
    const index = items.indexOf(event.target)
    let next
    switch (key) {
      case "Home": next = 0; break
      case "End": next = -1; break
      case "ArrowDown": next = (index + 1) % items.length; break
      case "ArrowUp": next = index <= 0 ? -1 : index - 1; break
      default: return
    }

    event.preventDefault()
    items.at(next)?.focus()
  }
}
