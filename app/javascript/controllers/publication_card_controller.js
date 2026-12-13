import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["permalink"]

  connect() {
    this.element.classList.add("cursor-pointer")
  }

  follow(event) {
    if (event.defaultPrevented || (event.button !== 0 && event.button !== 1)) return
    if (!(event.target instanceof Element) || event.target.closest("a, button")) return
    if (window.getSelection()?.isCollapsed === false) return

    event.preventDefault()
    if (event.button === 1 || event.metaKey || event.ctrlKey || event.shiftKey) {
      window.open(this.permalinkTarget.href, "_blank", "noopener,noreferrer")
    } else {
      this.permalinkTarget.click()
    }
  }
}
