/* Linux Wargame - Offline UI Helpers
 * Handles mobile nav, copy-to-clipboard (with plain-HTTP fallback),
 * single-panel switching for Challenges, and button switching for Commands.
 */
(function () {
  "use strict";

  document.documentElement.classList.add("js-enabled");

  function copyText(text, button) {
    function markCopied() {
      var orig = button.textContent;
      button.textContent = "Copied";
      button.classList.add("copied");
      window.setTimeout(function () {
        button.textContent = orig;
        button.classList.remove("copied");
      }, 1500);
    }

    if (navigator.clipboard && window.isSecureContext) {
      navigator.clipboard.writeText(text).then(markCopied).catch(function () {
        fallbackCopy(text, markCopied);
      });
    } else {
      fallbackCopy(text, markCopied);
    }
  }

  function fallbackCopy(text, onSuccess) {
    var textarea = document.createElement("textarea");
    textarea.value = text;
    textarea.setAttribute("readonly", "");
    textarea.style.position = "fixed";
    textarea.style.left = "-9999px";
    document.body.appendChild(textarea);
    textarea.select();
    try {
      if (document.execCommand("copy")) {
        onSuccess();
      }
    } finally {
      document.body.removeChild(textarea);
    }
  }

  function initCopyButtons() {
    var blocks = document.querySelectorAll(".code-block");
    blocks.forEach(function (block) {
      var pre = block.querySelector("pre");
      if (!pre || block.querySelector(".copy-btn")) {
        return;
      }
      var btn = document.createElement("button");
      btn.type = "button";
      btn.className = "copy-btn";
      btn.textContent = "Copy";
      btn.addEventListener("click", function () {
        copyText(pre.textContent.trim(), btn);
      });
      block.appendChild(btn);
    });
  }

  function initMobileNav() {
    var toggle = document.getElementById("nav-toggle");
    var nav = document.getElementById("main-nav");
    if (!toggle || !nav) {
      return;
    }
    toggle.addEventListener("click", function () {
      var open = nav.classList.toggle("open");
      toggle.setAttribute("aria-expanded", open ? "true" : "false");
    });
  }

  function initPanelSwitcher(panelSelector, linkSelector, hashPrefix) {
    var panels = Array.prototype.slice.call(document.querySelectorAll(panelSelector));
    var links = Array.prototype.slice.call(document.querySelectorAll(linkSelector));
    if (!panels.length) {
      return;
    }

    function showPanel(targetId, pushHash) {
      var matched = panels.some(function (p) { return p.id === targetId; });
      var activeId = matched ? targetId : panels[0].id;

      panels.forEach(function (panel) {
        if (panel.id === activeId) {
          panel.classList.add("active");
        } else {
          panel.classList.remove("active");
        }
      });

      links.forEach(function (link) {
        if (link.getAttribute("href") === "#" + activeId) {
          link.classList.add("active");
        } else {
          link.classList.remove("active");
        }
      });

      if (pushHash && window.history && window.history.replaceState) {
        window.history.replaceState(null, "", "#" + activeId);
      }
    }

    var triggers = document.querySelectorAll('a[href^="' + hashPrefix + '"]');
    triggers.forEach(function (trigger) {
      trigger.addEventListener("click", function (event) {
        var href = trigger.getAttribute("href") || "";
        var id = href.slice(1);
        if (id && panels.some(function (p) { return p.id === id; })) {
          event.preventDefault();
          showPanel(id, true);
          window.scrollTo({ top: 0, behavior: "smooth" });
        }
      });
    });

    window.addEventListener("hashchange", function () {
      var id = (window.location.hash || "").slice(1);
      showPanel(id, false);
    });

    var initialId = (window.location.hash || "").slice(1);
    showPanel(initialId, false);
  }

  function updateServerHost() {
    var host = window.location.hostname || "192.168.1.100";
    var nodes = document.querySelectorAll(".js-server-host");
    nodes.forEach(function (node) {
      node.textContent = host;
    });
  }

  document.addEventListener("DOMContentLoaded", function () {
    updateServerHost();
    initCopyButtons();
    initMobileNav();
    initPanelSwitcher(".level-panel[id]", ".js-level-nav a", "#level-");
    initPanelSwitcher(".cmd-panel[id]", ".js-cmd-nav a", "#");
  });
})();
