/* Napoleon War — small, dependency-free enhancements */
(function () {
  "use strict";

  document.documentElement.classList.add("js");

  var reduceMotion = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  var header = document.querySelector("[data-header]");
  var nav = document.querySelector("[data-nav]");
  var navToggle = document.querySelector("[data-nav-toggle]");
  var progress = document.querySelector("[data-progress]");

  function updateProgress() {
    if (!progress) return;
    var max = document.documentElement.scrollHeight - window.innerHeight;
    var ratio = max > 0 ? window.scrollY / max : 0;
    progress.style.transform = "scaleX(" + Math.min(1, Math.max(0, ratio)) + ")";
  }

  function onScroll() {
    if (header) header.classList.toggle("is-scrolled", window.scrollY > 24);
    updateProgress();
  }

  onScroll();
  window.addEventListener("scroll", onScroll, { passive: true });
  window.addEventListener("resize", updateProgress);

  var emberLayer = document.querySelector("[data-embers]");
  if (emberLayer && !reduceMotion) {
    for (var i = 0; i < 16; i++) {
      var ember = document.createElement("span");
      ember.className = "ember";
      ember.style.left = (4 + Math.random() * 92) + "%";
      ember.style.animationDuration = (6 + Math.random() * 7).toFixed(2) + "s";
      ember.style.animationDelay = (-Math.random() * 10).toFixed(2) + "s";
      ember.style.opacity = "0";
      ember.style.setProperty("--ember-dx", (Math.random() * 90 - 45).toFixed(0) + "px");
      emberLayer.appendChild(ember);
    }
  }

  if (nav && navToggle) {
    navToggle.addEventListener("click", function () {
      var open = nav.classList.toggle("is-open");
      navToggle.setAttribute("aria-expanded", open ? "true" : "false");
    });

    nav.querySelectorAll("a").forEach(function (link) {
      link.addEventListener("click", function () {
        nav.classList.remove("is-open");
        navToggle.setAttribute("aria-expanded", "false");
      });
    });

    document.addEventListener("keydown", function (event) {
      if (event.key === "Escape" && nav.classList.contains("is-open")) {
        nav.classList.remove("is-open");
        navToggle.setAttribute("aria-expanded", "false");
        navToggle.focus();
      }
    });
  }

  var revealNodes = document.querySelectorAll("[data-reveal]");
  if ("IntersectionObserver" in window) {
    var observer = new IntersectionObserver(
      function (entries) {
        entries.forEach(function (entry) {
          if (!entry.isIntersecting) return;
          entry.target.classList.add("is-visible");
          observer.unobserve(entry.target);
        });
      },
      { rootMargin: "0px 0px -8% 0px", threshold: 0.12 }
    );
    revealNodes.forEach(function (node) {
      observer.observe(node);
    });
  } else {
    revealNodes.forEach(function (node) {
      node.classList.add("is-visible");
    });
  }

  var filterButtons = document.querySelectorAll("[data-filter]");
  var unitCards = document.querySelectorAll("[data-class]");
  if (filterButtons.length && unitCards.length) {
    filterButtons.forEach(function (button) {
      button.addEventListener("click", function () {
        var filter = button.getAttribute("data-filter");
        filterButtons.forEach(function (other) {
          var active = other === button;
          other.classList.toggle("is-active", active);
          other.setAttribute("aria-pressed", active ? "true" : "false");
        });
        unitCards.forEach(function (card) {
          var show = filter === "all" || card.getAttribute("data-class") === filter;
          card.classList.toggle("is-hidden", !show);
          if (show) {
            card.classList.add("is-visible");
          }
        });
      });
    });
  }

  var dialog = document.querySelector("[data-lightbox-dialog]");
  var dialogImage = document.querySelector("[data-lightbox-image]");
  var closeButton = document.querySelector("[data-lightbox-close]");

  function closeLightbox() {
    if (!dialog) return;
    if (typeof dialog.close === "function") dialog.close();
    else dialog.removeAttribute("open");
  }

  if (dialog && dialogImage && typeof dialog.showModal === "function") {
    document.querySelectorAll("[data-lightbox]").forEach(function (trigger) {
      trigger.addEventListener("click", function () {
        dialogImage.src = trigger.getAttribute("data-lightbox");
        var inner = trigger.querySelector("img");
        dialogImage.alt = inner ? inner.alt : "游戏截图";
        dialog.showModal();
      });
    });

    if (closeButton) closeButton.addEventListener("click", closeLightbox);

    dialog.addEventListener("click", function (event) {
      if (event.target === dialog) closeLightbox();
    });

    dialog.addEventListener("cancel", function (event) {
      event.preventDefault();
      closeLightbox();
    });
  }

  var heroVisual = document.querySelector(".hero-visual");
  var fieldCard = document.querySelector(".field-card");
  if (heroVisual && fieldCard && !reduceMotion && window.matchMedia && window.matchMedia("(hover: hover)").matches) {
    var tiltFrame = null;
    heroVisual.addEventListener("pointermove", function (event) {
      if (tiltFrame) return;
      tiltFrame = window.requestAnimationFrame(function () {
        var rect = heroVisual.getBoundingClientRect();
        var px = (event.clientX - rect.left) / rect.width - 0.5;
        var py = (event.clientY - rect.top) / rect.height - 0.5;
        fieldCard.style.setProperty("--tilt-r", (px * 2.2).toFixed(2) + "deg");
        fieldCard.style.setProperty("--tilt-x", (px * -8).toFixed(2) + "px");
        fieldCard.style.setProperty("--tilt-y", (py * -6).toFixed(2) + "px");
        tiltFrame = null;
      });
    });
    heroVisual.addEventListener("pointerleave", function () {
      fieldCard.style.setProperty("--tilt-r", "0deg");
      fieldCard.style.setProperty("--tilt-x", "0px");
      fieldCard.style.setProperty("--tilt-y", "0px");
    });
  }

  var counters = document.querySelectorAll("[data-count]");
  if (counters.length) {
    if (reduceMotion || !("IntersectionObserver" in window)) {
      counters.forEach(function (node) {
        node.textContent = node.getAttribute("data-count");
      });
    } else {
      var counterObserver = new IntersectionObserver(
        function (entries) {
          entries.forEach(function (entry) {
            if (!entry.isIntersecting) return;
            var node = entry.target;
            var target = parseInt(node.getAttribute("data-count"), 10) || 0;
            var start = null;
            function step(timestamp) {
              if (!start) start = timestamp;
              var t = Math.min(1, (timestamp - start) / 900);
              var eased = 1 - Math.pow(1 - t, 3);
              node.textContent = Math.round(target * eased);
              if (t < 1) window.requestAnimationFrame(step);
            }
            node.textContent = "0";
            window.requestAnimationFrame(step);
            counterObserver.unobserve(node);
          });
        },
        { threshold: 0.6 }
      );
      counters.forEach(function (node) {
        counterObserver.observe(node);
      });
    }
  }

  var copyButton = document.querySelector("[data-copy]");
  var codeNode = document.querySelector("[data-code]");
  if (copyButton && codeNode && navigator.clipboard) {
    copyButton.addEventListener("click", function () {
      navigator.clipboard.writeText(codeNode.textContent).then(function () {
        var original = copyButton.textContent;
        copyButton.textContent = "已复制";
        copyButton.disabled = true;
        window.setTimeout(function () {
          copyButton.textContent = original;
          copyButton.disabled = false;
        }, 1600);
      });
    });
  }
})();
