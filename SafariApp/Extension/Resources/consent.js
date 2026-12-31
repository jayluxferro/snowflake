/* global chrome availableLangs fill Messages set_lang_direction getLang*/

window.onload = function(){
  const port = chrome.runtime.connect({
    name: "consent"
  });

  async function sendMessage(kind, data) {
    await chrome.runtime.sendMessage({
      kind: kind,
      data: data
    });
  }

  function diffuseRemoteValue(kind, name, value) {
    sendMessage('diffuse-value', {kind: kind, name: name, value: value}).then();
  }

  var consentMessages = null;

  let gotLang = getLang();
  fetch(`./_locales/${gotLang}/messages.json`)
  .then((res) => {
    if (!res.ok) { return; }
    return res.json();
  })
  .then((json) => {
    var language = document.getElementById('language-switcher');
    var lang = `${gotLang}`;
    set_lang_direction(lang);
    language.innerText = `${availableLangs.get(lang)} (${lang})`;
    consentMessages = new Messages(json);
    fill(document.body, (m) => {
      return consentMessages.getMessage(m);
    });
  });
  var button = document.getElementById("consent");
  button.addEventListener("click", function() {
    // eslint-disable-next-line no-undef
    if( false === false ){
      port.postMessage({ consent: true });
    } else {
      diffuseRemoteValue("snowflake-preference", "snowflake-consented", true);
      diffuseRemoteValue("snowflake-preference", "snowflake-enabled", true);
    }

    button.setAttribute("data-msgid", "__MSG_consented__");
    if (consentMessages) {
      fill(button, (m) => consentMessages.getMessage(m));
    } else if (chrome.i18n && typeof chrome.i18n.getMessage === "function") {
      button.textContent = chrome.i18n.getMessage("consented") || "Consented";
    }
  });
  var removeBtn = document.getElementById("remove");
  removeBtn.addEventListener("click", function() {
    if (chrome.management && typeof chrome.management.uninstallSelf === "function") {
      chrome.management.uninstallSelf({ showConfirmDialog: true });
    } else {
      try { port.postMessage({ enabled: false }); } catch (_) {}
      let notice = document.getElementById("safari-uninstall-notice");
      if (!notice) {
        notice = document.createElement("p");
        notice.id = "safari-uninstall-notice";
        notice.className = "alert alert-info mt-3";
        notice.textContent = "To disable or remove Snowflake in Safari, open Safari \u2192 Settings \u2192 Extensions and uncheck Snowflake, or move Snowflake.app to the Trash.";
        removeBtn.insertAdjacentElement("afterend", notice);
      }
    }
  });
};

// Safari UI enhancement: toggle language dropdown without bootstrap.js
document.addEventListener("DOMContentLoaded", function() {
  const toggleBtn = document.getElementById("language-switcher");
  const menu = document.getElementById("supported-languages");
  if (!toggleBtn || !menu) return;
  toggleBtn.addEventListener("click", function(event) {
    event.stopPropagation();
    const isOpen = menu.classList.toggle("show");
    toggleBtn.setAttribute("aria-expanded", String(isOpen));
  });
  document.addEventListener("click", function() {
    menu.classList.remove("show");
    toggleBtn.setAttribute("aria-expanded", "false");
  });
});
