/* ==========================================================================
   fgsbootstrap — interaction + GSAP choreography
   Design rule: content must never depend on animation success to be readable.
   ========================================================================== */
(function () {
  "use strict";

  var reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  var hasGSAP = !!window.gsap;

  // --- Footer year ---
  var yearEl = document.getElementById("year");
  if (yearEl) yearEl.textContent = new Date().getFullYear();

  // --- Header scroll state ---
  var header = document.getElementById("site-header");
  function onScroll() {
    if (header) header.classList.toggle("is-scrolled", window.scrollY > 20);
  }
  onScroll();
  window.addEventListener("scroll", onScroll, { passive: true });

  // --- Theme toggle ---
  var themeToggle = document.getElementById("theme-toggle");
  var themeMeta = document.querySelector('meta[name="theme-color"]');
  function currentTheme() {
    return document.documentElement.getAttribute("data-theme") === "dark" ? "dark" : "light";
  }
  function applyTheme(theme, persist) {
    if (theme === "dark") document.documentElement.setAttribute("data-theme", "dark");
    else document.documentElement.removeAttribute("data-theme");
    if (themeToggle) {
      var dark = theme === "dark";
      themeToggle.setAttribute("aria-pressed", dark ? "true" : "false");
      themeToggle.setAttribute("aria-label", dark ? "Switch to light theme" : "Switch to dark theme");
      themeToggle.setAttribute("title", dark ? "Switch to light theme" : "Switch to dark theme");
    }
    if (themeMeta) themeMeta.setAttribute("content", theme === "dark" ? "#0f1a16" : "#1a3f33");
    if (persist) {
      try { localStorage.setItem("fgs-theme", theme); } catch (e) {}
    }
  }
  applyTheme(currentTheme(), false);
  if (themeToggle) {
    themeToggle.addEventListener("click", function () {
      applyTheme(currentTheme() === "dark" ? "light" : "dark", true);
    });
  }

  // --- Mobile nav ---
  var navToggle = document.getElementById("nav-toggle");
  var nav = document.getElementById("site-nav");
  if (navToggle && nav) {
    navToggle.addEventListener("click", function () {
      var open = nav.classList.toggle("is-open");
      navToggle.classList.toggle("is-open", open);
      navToggle.setAttribute("aria-expanded", open ? "true" : "false");
      navToggle.setAttribute("aria-label", open ? "Close menu" : "Open menu");
    });
    nav.querySelectorAll("a").forEach(function (link) {
      link.addEventListener("click", function () {
        nav.classList.remove("is-open");
        navToggle.classList.remove("is-open");
        navToggle.setAttribute("aria-expanded", "false");
      });
    });
  }

  // --- Code tabs + copy ---
  var tabs = Array.prototype.slice.call(document.querySelectorAll(".code-tab"));
  var panels = Array.prototype.slice.call(document.querySelectorAll("[data-tab-panel]"));
  function activateTab(name) {
    tabs.forEach(function (t) {
      var active = t.getAttribute("data-tab") === name;
      t.classList.toggle("is-active", active);
      t.setAttribute("aria-selected", active ? "true" : "false");
    });
    panels.forEach(function (p) { p.hidden = p.getAttribute("data-tab-panel") !== name; });
  }
  tabs.forEach(function (tab, i) {
    tab.addEventListener("click", function () { activateTab(tab.getAttribute("data-tab")); });
    tab.addEventListener("keydown", function (e) {
      if (e.key !== "ArrowRight" && e.key !== "ArrowLeft") return;
      e.preventDefault();
      var next = tabs[(i + (e.key === "ArrowRight" ? 1 : tabs.length - 1)) % tabs.length];
      activateTab(next.getAttribute("data-tab"));
      next.focus();
    });
  });
  document.querySelectorAll("[data-copy]").forEach(function (btn) {
    btn.addEventListener("click", function () {
      var card = btn.closest(".code-card");
      if (!card) return;
      var code = card.querySelector("[data-tab-panel]:not([hidden]) [data-code]") || card.querySelector("[data-code]");
      if (!code) return;
      var text = code.textContent;
      var old = btn.textContent;
      function done() {
        btn.textContent = "Copied";
        setTimeout(function () { btn.textContent = old; }, 1600);
      }
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text).then(done).catch(done);
      } else {
        var ta = document.createElement("textarea");
        ta.value = text;
        document.body.appendChild(ta);
        ta.select();
        try { document.execCommand("copy"); done(); } catch (e) {}
        document.body.removeChild(ta);
      }
    });
  });

  // --- Default visible state (no JS / failed CDN / reduced motion) ---
  var progress = document.querySelector(".term-progress span");
  if (progress) progress.style.width = "78%";

  if (reduceMotion || !hasGSAP) return;

  var gsap = window.gsap;

  // --- Hero intro: scoped strictly to .hero so lower sections are never touched ---
  var heroTl = gsap.timeline({ defaults: { ease: "power3.out" } });
  heroTl
    .from(".site-header", { y: -24, opacity: 0, duration: 0.7 })
    .from(".hero [data-animate='fade-up']", { y: 26, opacity: 0, duration: 0.85, stagger: 0.08 }, "-=0.35")
    .from(".hero-visual", { y: 36, opacity: 0, duration: 0.95 }, "-=0.7")
    .from(".term-steps > div", { x: -10, opacity: 0, duration: 0.4, stagger: 0.08 }, "-=0.55")
    .fromTo(".term-progress span", { width: "0%" }, { width: "78%", duration: 1.0, ease: "power2.inOut" }, "-=0.4")
    .from(".scroll-cue", { opacity: 0, y: 8, duration: 0.6 }, "-=0.5");

  // Ambient glows (pure decoration, never blocks content)
  gsap.to(".bg-glow--a", { x: 60, y: 40, duration: 18, repeat: -1, yoyo: true, ease: "sine.inOut" });
  gsap.to(".bg-glow--b", { x: -40, y: -30, duration: 22, repeat: -1, yoyo: true, ease: "sine.inOut" });
  gsap.to(".cta-glow", { x: 40, scale: 1.08, duration: 8, repeat: -1, yoyo: true, ease: "sine.inOut" });

  // --- Scroll reveals via IntersectionObserver + GSAP tweens ---
  // Unlike ScrollTrigger `from()` tweens, this cannot leave copy stuck at opacity: 0.
  var revealTargets = Array.prototype.slice.call(document.querySelectorAll("[data-animate]"))
    .filter(function (el) { return !el.closest(".hero"); });
  var revealed = new Set();
  var planRevealed = false;

  function reveal(el) {
    if (revealed.has(el)) return;
    revealed.add(el);
    gsap.to(el, {
      opacity: 1,
      y: 0,
      scale: 1,
      duration: 0.75,
      ease: "power3.out",
      overwrite: "auto",
      clearProps: "transform,opacity"
    });
  }

  function isNearViewport(el) {
    var r = el.getBoundingClientRect();
    return r.top < window.innerHeight * 0.98 && r.bottom > 0;
  }

  // Hide only elements genuinely below the fold at init.
  revealTargets.forEach(function (el) {
    if (!isNearViewport(el)) gsap.set(el, { opacity: 0, y: 26 });
  });

  // Failsafe: on any scroll/resize, reveal anything currently in view.
  // This guarantees no section can stay invisible if IntersectionObserver misses.
  function revealVisible() {
    revealTargets.forEach(function (el) {
      if (isNearViewport(el)) reveal(el);
    });
    var p = document.querySelector(".workflow-panel");
    var rows = document.querySelectorAll(".plan-row");
    if (!planRevealed && p && rows.length && isNearViewport(p)) {
      planRevealed = true;
      gsap.to(rows, { opacity: 1, x: 0, duration: 0.5, stagger: 0.04, ease: "power2.out", overwrite: "auto", clearProps: "transform,opacity" });
    }
  }
  window.addEventListener("scroll", revealVisible, { passive: true });
  window.addEventListener("resize", revealVisible);
  window.addEventListener("load", revealVisible);
  setTimeout(revealVisible, 350);

  if ("IntersectionObserver" in window) {
    var observer = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (!entry.isIntersecting) return;
        var el = entry.target;
        var kind = el.getAttribute("data-animate");
        var idx = Array.prototype.indexOf.call(revealTargets, el);
        var delay = kind === "card" ? (idx % 3) * 0.06 : 0;
        if (delay) gsap.delayedCall(delay, function () { reveal(el); });
        else reveal(el);
        observer.unobserve(el);
      });
    }, { rootMargin: "0px 0px -4% 0px", threshold: 0.01 });
    revealTargets.forEach(function (el) { observer.observe(el); });

    var panel = document.querySelector(".workflow-panel");
    var planRows = Array.prototype.slice.call(document.querySelectorAll(".plan-row"));
    if (panel && planRows.length && !isNearViewport(panel)) {
      gsap.set(planRows, { opacity: 0, x: 14 });
    }
  }

  // --- Optional ScrollTrigger parallax (guarded; never required for visibility) ---
  if (window.ScrollTrigger) {
    gsap.registerPlugin(window.ScrollTrigger);
    gsap.to(".terminal-window", {
      yPercent: -5,
      ease: "none",
      scrollTrigger: { trigger: ".hero", start: "top top", end: "bottom top", scrub: 1 }
    });
    window.addEventListener("load", function () { window.ScrollTrigger.refresh(); });
  }
})();
