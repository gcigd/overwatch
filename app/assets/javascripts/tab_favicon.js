(() => {
  const favicon = document.querySelector('link[rel="icon"][data-dark-href]');
  const dark = window.matchMedia?.("(prefers-color-scheme: dark)");
  const light = window.matchMedia?.("(prefers-color-scheme: light)");
  if (!favicon || !dark || !light) return;

  const fallback = favicon.getAttribute("href");
  const update = () => {
    favicon.href = dark.matches ? favicon.dataset.darkHref
      : light.matches ? favicon.dataset.lightHref
      : fallback;
  };

  dark.addEventListener?.("change", update);
  update();
})();
