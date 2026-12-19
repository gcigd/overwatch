const widget = document.getElementById("turnstile-widget")
const error = document.getElementById("turnstile-error")
const form = widget.closest("form")
const resend = widget.dataset.execution === "execute"
const button = form.querySelector("[data-resend-code-target='button']")
let script
let timer
let widgetId
let size
let active

function cancel() {
  active = null
  clearTimeout(timer)
  if (resend) {
    button.disabled = false
    form.removeAttribute("aria-busy")
    widget.hidden = true
  }
}

function load() {
  const attempt = Symbol()
  active = attempt
  error.hidden = true
  if (resend) {
    button.disabled = true
    form.setAttribute("aria-busy", "true")
    widget.hidden = false
  }

  function failed() {
    if (active === attempt) {
      cancel()
      error.hidden = false
    }
    return true
  }

  function passed(token) {
    if (active !== attempt) return
    if (!token) return failed()
    clearTimeout(timer)
    error.hidden = true
    if (resend) {
      // Consume this callback exactly once, without re-entering the submit handler.
      active = null
      form.elements["cf-turnstile-response"].value = token
      form.submit()
    }
  }

  function render() {
    if (active !== attempt) return
    try {
      if (widgetId != null) window.turnstile.remove(widgetId)
      size = resend || widget.clientWidth < 300 ? "compact" : "flexible"
      widgetId = window.turnstile.render(widget, {
        sitekey: widget.dataset.sitekey,
        size,
        retry: "never",
        ...(resend && {
          execution: "execute",
          appearance: "interaction-only",
          "response-field": false,
          "refresh-timeout": "never"
        }),
        callback: passed,
        "before-interactive-callback": () => {
          if (active === attempt) clearTimeout(timer)
        },
        "error-callback": failed,
        "timeout-callback": failed,
        "unsupported-callback": failed
      })
      if (resend && active === attempt) window.turnstile.execute(widgetId)
    } catch {
      failed()
    }
  }

  clearTimeout(timer)
  timer = setTimeout(failed, 15000)
  if (typeof window.turnstile?.render === "function") return render()

  script?.remove()
  script = document.createElement("script")
  script.src = "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit"
  script.onload = render
  script.onerror = failed
  document.head.append(script)
}

error.querySelector("button").addEventListener("click", load)
if (resend) {
  form.addEventListener("submit", event => {
    event.preventDefault()
    if (!button.disabled) load()
  })
  // Verifying an existing code takes precedence over any pending resend.
  document.querySelector("input[autocomplete='one-time-code']").form.addEventListener("submit", cancel)
  window.addEventListener("pagehide", cancel)
} else {
  // Flexible widgets cannot shrink below 300px.
  new ResizeObserver(() => {
    if (widgetId != null && size === "flexible" && widget.clientWidth < 300) load()
  }).observe(widget)
  load()
}
