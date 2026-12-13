const form = document.querySelector("[data-channel-form]");
const submit = form.querySelector("[data-pending-label]");
const readyLabel = submit.value;

form.addEventListener("submit", (event) => {
  if (form.getAttribute("aria-busy") === "true") {
    event.preventDefault();
    return;
  }

  form.setAttribute("aria-busy", "true");
  submit.value = submit.dataset.pendingLabel;
  submit.disabled = true;
});

window.addEventListener("pageshow", (event) => {
  if (event.persisted && form.getAttribute("aria-busy") === "true") {
    form.removeAttribute("aria-busy");
    submit.value = readyLabel;
    submit.disabled = false;
  }
});
