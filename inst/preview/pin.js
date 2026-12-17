"use strict";

const viewLinks = document.querySelectorAll("[data-pin-view]");
const viewPanels = document.querySelectorAll("[data-pin-panel]");

function showPinView() {
  const requested = window.location.hash.slice(1);
  const view = Array.from(viewPanels).some(panel => panel.id === requested)
    ? requested : "overview";
  viewPanels.forEach(panel => { panel.hidden = panel.id !== view; });
  viewLinks.forEach(link => {
    if (link.dataset.pinView === view) link.setAttribute("aria-current", "page");
    else link.removeAttribute("aria-current");
  });
  window.dispatchEvent(new Event("resize"));
}

if (viewLinks.length) {
  window.addEventListener("load", showPinView);
  window.addEventListener("hashchange", showPinView);
}

const RESET_DELAY_MS = 2000;
const copyResets = new WeakMap();

// Shows a copy state on the button and in its live region, then restores "Copy".
function showCopyState(button, label, announcement, copied) {
  clearTimeout(copyResets.get(button));
  const status = button.parentElement.querySelector("[role=status]");
  button.querySelector("[data-copy-label]").textContent = label;
  status.textContent = announcement;
  if (copied) button.dataset.copied = "true";
  else delete button.dataset.copied;
  copyResets.set(button, setTimeout(() => {
    button.querySelector("[data-copy-label]").textContent = "Copy";
    status.textContent = "";
    delete button.dataset.copied;
  }, RESET_DELAY_MS));
}

document.querySelectorAll("[data-copy-code]").forEach(button => {
  button.hidden = false;
  button.addEventListener("click", async () => {
    const code = document.getElementById(button.dataset.copyCode);
    const name = button.dataset.copyName;
    try {
      await navigator.clipboard.writeText(code.textContent);
      showCopyState(button, "Copied!", `${name} code copied to the clipboard`, true);
    } catch {
      const range = document.createRange();
      range.selectNodeContents(code);
      const selection = window.getSelection();
      selection.removeAllRanges();
      selection.addRange(range);
      showCopyState(button, "Selected — copy to clipboard", `${name} code selected. Copy it to the clipboard.`, false);
    }
  });
});

if (window.hljs) {
  hljs.registerLanguage("python", highlight_python);
  hljs.registerLanguage("r", highlight_r);
  document.querySelectorAll(".pin-code code").forEach(code => hljs.highlightBlock(code));
}
