(() => {
  const key = "crypt.cookie-notice.v1";
  const notice = document.getElementById("cookie-notice");
  const heading = document.getElementById("cookie-notice-title");
  const message = document.getElementById("cookie-notice-message");
  const details = document.getElementById("cookie-notice-details");
  const close = document.getElementById("cookie-notice-close");

  function updateLanguage() {
    let savedLanguage;
    try {
      savedLanguage = localStorage.getItem("crypt.language");
    } catch {
      // The browser language still applies.
    }
    const english = (savedLanguage || navigator.language || "").toLowerCase().split("-")[0] === "en";
    notice.lang = english ? "en" : "ru";
    heading.textContent = english ? "Cookies and saves" : "Cookie и сохранения";
    message.textContent = english
      ? "The game uses a session cookie to keep you signed in. Your browser also stores your language and unfinished runs."
      : "Игра использует техническую cookie, чтобы сохранять вход в аккаунт. Браузер также хранит выбранный язык и прогресс незавершённых забегов.";
    details.textContent = english ? "Cookie policy (Russian)" : "Подробнее о cookie";
    close.textContent = english ? "Got it" : "Понятно";
  }

  try {
    if (localStorage.getItem(key) === "seen") return;
  } catch {
    // The notice remains usable with browser storage disabled.
  }

  updateLanguage();
  notice.hidden = false;
  window.addEventListener("crypt-language-changed", updateLanguage);
  close.addEventListener("click", () => {
    notice.hidden = true;
    window.removeEventListener("crypt-language-changed", updateLanguage);
    try {
      localStorage.setItem(key, "seen");
    } catch {
      // The dismissal still applies to the current page.
    }
  });
})();
