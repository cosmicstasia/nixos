// Route external links clicked in X's web app to Zen through the native
// messaging host, leaving in-app navigation and sign-in flows in Chromium.
(() => {
  "use strict";

  // Keep sign-in providers inside the app profile so OAuth returns to X here.
  const PASSTHROUGH_HOSTS = new Set([
    "accounts.google.com",
    "accounts.youtube.com",
    "appleid.apple.com",
    "login.microsoftonline.com",
    "login.live.com",
  ]);

  function isInternalHost(hostname) {
    const host = hostname.toLowerCase();
    return (
      host === "x.com" ||
      host.endsWith(".x.com") ||
      host === "twitter.com" ||
      host.endsWith(".twitter.com") ||
      PASSTHROUGH_HOSTS.has(host)
    );
  }

  function externalUrl(event) {
    if (event.defaultPrevented || !event.isTrusted)
      return null;
    if (event.button !== 0 && event.button !== 1)
      return null;

    const anchor = event.composedPath().find(
      (node) => node instanceof HTMLAnchorElement && node.href
    );
    if (!anchor || anchor.hasAttribute("download"))
      return null;

    const raw = anchor.getAttribute("href");
    if (!raw || raw.startsWith("#"))
      return null;

    let url;
    try {
      url = new URL(anchor.href, location.href);
    } catch {
      return null;
    }
    if (url.protocol !== "http:" && url.protocol !== "https:")
      return null;
    if (isInternalHost(url.hostname))
      return null;
    return url.href;
  }

  function onClick(event) {
    const url = externalUrl(event);
    if (!url)
      return;

    event.preventDefault();
    event.stopImmediatePropagation();
    event.stopPropagation();

    chrome.runtime.sendMessage({ type: "open-external", url }, (response) => {
      if (chrome.runtime.lastError || !response || !response.ok)
        location.assign(url);
    });
  }

  document.addEventListener("click", onClick, true);
  document.addEventListener("auxclick", onClick, true);
})();
