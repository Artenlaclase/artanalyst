// Translate recognized legacy hash routes before Flutter reads the URL.
// Accept only this application's relative routes; never redirect off-site.
(function () {
  const hash = window.location.hash;
  if (!hash.startsWith("#/")) return;
  const base = new URL(document.baseURI);
  if (base.origin !== window.location.origin ||
      (window.location.pathname !== base.pathname &&
       window.location.pathname !== base.pathname + "index.html")) return;
  const route = hash.slice(1);
  const path = route.split("?")[0];
  if (!/^\/(?:catalogo|catalog|estudio|study|autorretratos|session\/self-portraits|semaforo-legal|licenses-guide|(?:artwork|obra)\/[a-zA-Z0-9_-]+)?\/?$/.test(path)) return;
  const target = new URL(route.slice(1), base);
  if (target.origin !== base.origin || !target.pathname.startsWith(base.pathname)) return;
  const query = target.search || window.location.search;
  window.history.replaceState(window.history.state, "", target.pathname + query);
})();
