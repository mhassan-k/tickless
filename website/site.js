// Tickless website. No dependencies, no tracking.

// Set this to a URL that accepts POST {email, plan} as JSON and the waitlist forms turn on.
// While it is empty, each form is replaced by a link to watch releases on GitHub.
const WAITLIST_ENDPOINT = "";

// Monthly or yearly prices on the pricing page.
(function billingToggle() {
  const buttons = document.querySelectorAll("[data-billing]");
  if (!buttons.length) return;

  function show(period) {
    buttons.forEach((b) => b.setAttribute("aria-pressed", String(b.dataset.billing === period)));
    document.querySelectorAll("[data-monthly]").forEach((el) => {
      el.textContent = period === "yearly" ? el.dataset.yearly : el.dataset.monthly;
    });
  }

  buttons.forEach((b) => b.addEventListener("click", () => show(b.dataset.billing)));
})();

// Waitlist forms.
(function waitlist() {
  const forms = document.querySelectorAll("form[data-waitlist]");
  if (!forms.length) return;

  const emailLooksRight = (value) => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value);

  forms.forEach((form) => {
    const fallback = form.parentElement.querySelector("[data-waitlist-fallback]");
    if (!WAITLIST_ENDPOINT) return; // The fallback stays visible.

    form.hidden = false;
    if (fallback) fallback.hidden = true;

    const message = form.querySelector(".form-msg");
    const button = form.querySelector("button[type=submit]");

    form.addEventListener("submit", async (event) => {
      event.preventDefault();
      const email = form.elements.email.value.trim();
      const plan = form.elements.plan ? form.elements.plan.value : "pro";

      message.className = "form-msg";
      if (!emailLooksRight(email)) {
        message.textContent = "That email address does not look right. Please check it.";
        message.classList.add("error");
        return;
      }

      button.disabled = true;
      message.textContent = "Adding you to the list.";
      try {
        const response = await fetch(WAITLIST_ENDPOINT, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ email, plan }),
        });
        if (!response.ok) throw new Error(String(response.status));
        form.reset();
        message.textContent = "You are on the list. Please check your inbox to confirm.";
      } catch {
        message.textContent = "That did not go through. Please try again in a minute.";
        message.classList.add("error");
      } finally {
        button.disabled = false;
      }
    });
  });
})();
