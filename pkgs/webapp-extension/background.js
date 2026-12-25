// Forward external-link requests from X's web app content script to the
// native messaging host, which opens them in the default browser (Zen).
const NATIVE_HOST = "dev.dotfiles.webapp_links";

chrome.runtime.onMessage.addListener((message, _sender, sendResponse) => {
  if (!message || message.type !== "open-external" || typeof message.url !== "string")
    return;
  if (!/^https?:\/\//i.test(message.url)) {
    sendResponse({ ok: false, error: "unsupported URL" });
    return;
  }

  chrome.runtime.sendNativeMessage(NATIVE_HOST, { url: message.url }, (response) => {
    if (chrome.runtime.lastError) {
      sendResponse({ ok: false, error: chrome.runtime.lastError.message });
      return;
    }
    sendResponse(response || { ok: false, error: "no response" });
  });
  return true;
});
