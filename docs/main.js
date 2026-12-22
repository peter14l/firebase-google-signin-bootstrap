/* ==========================================================================
   fgsbootstrap — interaction + GSAP choreography
   ========================================================================== */
(function () {
  "use strict";

  var reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  // --- Footer year ---
  var yearEl = document.getElementById("year");
  if (yearEl) yearEl.textContent = new Date().getFullYear();

  // --- Header scroll state ---
  var header = document.getElementById("site-header");
  var onScroll = function () {
    if (!header) return;
    header.classList.toggle("is-scrolled", window.scrollY > 20);
  };
  onScroll();
  window.addEventListener("scroll", onScroll, { passive: true });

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
  tabs.forEach(function (tab) {
    tab.addEventListener("click", function () { activateTab(tab.getAttribute("data-tab")); });
  });
  document.querySelectorAll("[data-copy]").forEach(function (btn) {
    btn.addEventListener("click", function () {
      var card = btn.closest(".code-card");
      if (!card) return;
      var code = card.querySelector("[data-code]");
      if (!code) return;
      var text = code.textContent;
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text).then(function () {
          var old = btn.textContent;
          btn.textContent = "Copied";
          setTimeout(function () { btn.textContent = old; }, 1600);
        });
      } else {
        var ta = document.createElement("textarea");
        ta.value = text; document.body.appendChild(ta); ta.select();
        try { document.execCommand("copy"); btn.textContent = "Copied"; setTimeout(function () { btn.textContent = "Copy"; }, 1600); } catch (e) {}
        document.body.removeChild(ta);
      }
    });
  });

  // --- GSAP animations ---
  if (!reduceMotion && window.gsap) {
    var gsap = window.gsap;
    gsap.registerPlugin(window.ScrollTrigger);

    // Hero intro
    var heroTl = gsap.timeline({ defaults: { ease: "power3.out" } });
    heroTl
      .from(".site-header", { y: -24, opacity: 0, duration: 0.7 })
      .from("[data-animate='fade-up']", { y: 28, opacity: 0, duration: 0.85, stagger: 0.09 }, "-=0.35")
      .from(".hero-visual", { y: 40, opacity: 0, rotateX: 8, duration: 1.0 }, "-=0.7")
      .from(".term-steps > div", { x: -12, opacity: 0, duration: 0.45, stagger: 0.09 }, "-=0.55")
      .to(".term-progress span", { width: "78%", duration: 1.1, ease: "power2.inOut" }, "-=0.4")
      .from(".scroll-cue", { opacity: 0, y: 8, duration: 0.6 }, "-=0.5");

    // Parallax on hero terminal
    gsap.to(".terminal-window", {
      yPercent: -6,
      ease: "none",
      scrollTrigger: { trigger: ".hero", start: "top top", end: "bottom top", scrub: 1 }
    });

    // Ambient glows drift
    gsap.to(".bg-glow--a", { x: 60, y: 40, duration: 18, repeat: -1, yoyo: true, ease: "sine.inOut" });
    gsap.to(".bg-glow--b", { x: -40, y: -30, duration: 22, repeat: -1, yoyo: true, ease: "sine.inOut" });

    // Section reveals
    gsap.utils.toArray("[data-animate='fade-up']").forEach(function (el) {
      if (el.closest(".hero")) return;
      gsap.from(el, {
        y: 30, opacity: 0, duration: 0.8, ease: "power3.out",
        scrollTrigger: { trigger: el, start: "top 88%", toggleActions: "play none none none" }
      });
    });

    gsap.utils.toArray("[data-animate='card']").forEach(function (el, i) {
      gsap.from(el, {
        y: 34, opacity: 0, duration: 0.75, ease: "power3.out", delay: (i % 3) * 0.07,
        scrollTrigger: { trigger: el, start: "top 90%" }
      });
    });

    gsap.utils.toArray("[data-animate='visual-in']").forEach(function (el) {
      if (el.closest(".hero")) return;
      gsap.from(el, {
        y: 30, opacity: 0, scale: 0.98, duration: 0.9, ease: "power3.out",
        scrollTrigger: { trigger: el, start: "top 88%" }
      });
    });

    // Plan rows gently stagger in
    gsap.from(".plan-row", {
      x: 18, opacity: 0, duration: 0.5, stagger: 0.06, ease: "power2.out",
      scrollTrigger: { trigger: ".workflow-panel", start: "top 82%" }
    });

    // CTA floating glow
    gsap.to(".cta-glow", { x: 40, scale: 1.08, duration: 8, repeat: -1, yoyo: true, ease: "sine.inOut" });
  } else {
    // Without GSAP, ensure everything is visible (CSS doesn't hide by default)
    var progress = document.querySelector(".term-progress span");
    if (progress) progress.style.width = "78%";
  }
})();
