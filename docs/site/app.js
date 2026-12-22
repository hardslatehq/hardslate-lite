/* ==========================================================================
   HARDSLATE - Vanilla ES6 Client-Side Interactive Telemetry Controller
   Zero external runtime dependencies. 100% static GitHub Pages / cPanel ready.
   ========================================================================== */

(() => {
  "use strict";

  /* ------------------------------------------------------------------------
     1. Interactive 3-Step Launch State Machine (Zero JS Clipboard Writes)
     ------------------------------------------------------------------------ */
  const toastEl = document.getElementById("copy-toast");
  const toastMsgEl = document.getElementById("copy-toast-msg");
  let toastTimer = null;

  function showToast(message) {
    if (!toastEl || !toastMsgEl) return;
    toastMsgEl.textContent = message;
    toastEl.classList.add("is-visible");
    if (toastTimer) window.clearTimeout(toastTimer);
    toastTimer = window.setTimeout(() => {
      toastEl.classList.remove("is-visible");
    }, 3600);
  }

  function selectElementText(el) {
    if (!el) return false;
    const selection = window.getSelection();
    if (!selection) return false;
    const range = document.createRange();
    range.selectNodeContents(el);
    selection.removeAllRanges();
    selection.addRange(range);
    return true;
  }

  function selectionMatchesElement(el) {
    if (!el) return false;
    const selection = window.getSelection();
    if (!selection || selection.isCollapsed || selection.rangeCount === 0) return false;
    const selectedText = selection.toString().trim();
    if (!selectedText) return false;
    if (typeof selection.containsNode === "function" && selection.containsNode(el, true)) {
      return true;
    }
    const elText = el.textContent.trim();
    return elText.length > 0 && selectedText === elText;
  }

  function setButtonLabel(btn, text) {
    if (!btn) return;
    const labelEl = btn.querySelector("span") || btn;
    labelEl.textContent = text;
  }

  function initSelectButtons() {
    const heroCard = document.getElementById("hero-launch-card");
    const heroPill = document.getElementById("hero-state-pill");
    const heroScroll = document.getElementById("hero-cmd-scroll");
    const heroCmd = document.getElementById("hero-cmd-text");
    const heroBtn = document.getElementById("hero-select-btn");
    const heroSteps = heroCard ? Array.from(heroCard.querySelectorAll("[data-launch-step]")) : [];

    const footerBar = document.getElementById("footer-cta-bar");
    const footerCmd = document.getElementById("footer-cmd-text");
    const footerBtn = document.getElementById("footer-select-btn");
    const footerHint = document.getElementById("footer-cta-hint");
    const footerDefaultHint = footerHint ? footerHint.innerHTML : "";

    const controllers = [];

    function updateStepList(stepEls, state) {
      stepEls.forEach((stepEl) => {
        const num = Number(stepEl.getAttribute("data-launch-step"));
        const idxEl = stepEl.querySelector(".launch-step-idx");
        const defaultIdx = idxEl ? idxEl.getAttribute("data-default-idx") || String(num) : String(num);
        const isDone = (state === "selected" && num === 1) || (state === "copied" && num <= 2);
        const isActive =
          (state === "idle" && num === 1) ||
          (state === "selected" && num === 2) ||
          (state === "copied" && num === 3);

        stepEl.classList.toggle("is-done", isDone);
        stepEl.classList.toggle("is-active", isActive);
        if (idxEl) {
          idxEl.textContent = isDone ? "OK" : defaultIdx;
        }
      });
    }

    function createController(cfg) {
      const ctrl = {
        targetEl: cfg.targetEl,
        scrollEl: cfg.scrollEl || null,
        containerEl: cfg.containerEl || null,
        btnEl: cfg.btnEl || null,
        state: "idle",
        setState(nextState, notify) {
          if (ctrl.state === nextState && nextState === "copied") return;
          ctrl.state = nextState;
          if (ctrl.containerEl) {
            ctrl.containerEl.setAttribute("data-launch-state", nextState);
          }
          if (ctrl.btnEl) {
            ctrl.btnEl.classList.toggle("is-selected", nextState === "selected");
            ctrl.btnEl.classList.toggle("is-copied-cue", nextState === "copied");
            if (nextState === "idle") {
              setButtonLabel(ctrl.btnEl, "1. Highlight Command");
            } else if (nextState === "selected") {
              setButtonLabel(ctrl.btnEl, "2. Now Press Ctrl + C");
            } else if (nextState === "copied") {
              setButtonLabel(ctrl.btnEl, "Copied - Paste in PowerShell");
            }
          }
          if (typeof cfg.onStateChange === "function") {
            cfg.onStateChange(nextState);
          }
          if (notify) {
            if (nextState === "selected") {
              showToast("Highlighted. Now press Ctrl+C to copy.");
            } else if (nextState === "copied") {
              showToast("Copied. Press Win, open PowerShell, press Ctrl+V and Enter.");
            }
          }
        },
        highlight() {
          if (!ctrl.targetEl) return;
          if (ctrl.scrollEl && typeof ctrl.scrollEl.scrollLeft === "number") {
            ctrl.scrollEl.scrollLeft = 0;
          }
          selectElementText(ctrl.targetEl);
          ctrl.setState("selected", true);
        }
      };
      return ctrl;
    }

    if (heroCmd) {
      const heroCtrl = createController({
        targetEl: heroCmd,
        scrollEl: heroScroll,
        containerEl: heroCard,
        btnEl: heroBtn,
        onStateChange(state) {
          updateStepList(heroSteps, state);
          if (!heroPill) return;
          if (state === "idle") {
            heroPill.textContent = "Step 1 of 3";
          } else if (state === "selected") {
            heroPill.textContent = "Step 2 of 3 - Press Ctrl+C";
          } else if (state === "copied") {
            heroPill.textContent = "Copied - Step 3 of 3";
          }
        }
      });
      controllers.push(heroCtrl);

      if (heroBtn) {
        heroBtn.addEventListener("click", () => heroCtrl.highlight());
      }
      if (heroScroll) {
        heroScroll.addEventListener("click", () => heroCtrl.highlight());
        heroScroll.addEventListener("keydown", (ev) => {
          if (ev.key === "Enter" || ev.key === " ") {
            ev.preventDefault();
            heroCtrl.highlight();
          }
        });
      }
    }

    if (footerCmd) {
      const footerCtrl = createController({
        targetEl: footerCmd,
        containerEl: footerBar,
        btnEl: footerBtn,
        onStateChange(state) {
          if (!footerHint) return;
          if (state === "idle") {
            footerHint.innerHTML = footerDefaultHint;
          } else if (state === "selected") {
            footerHint.textContent = "Command highlighted. Press Ctrl+C now to copy.";
          } else if (state === "copied") {
            footerHint.textContent = "Copied. Press Win, open PowerShell, press Ctrl+V and Enter.";
          }
        }
      });
      controllers.push(footerCtrl);

      if (footerBtn) {
        footerBtn.addEventListener("click", () => footerCtrl.highlight());
      }
      footerCmd.addEventListener("click", () => footerCtrl.highlight());
      footerCmd.addEventListener("keydown", (ev) => {
        if (ev.key === "Enter" || ev.key === " ") {
          ev.preventDefault();
          footerCtrl.highlight();
        }
      });
    }

    function markMatchingCopied() {
      controllers.forEach((ctrl) => {
        if (selectionMatchesElement(ctrl.targetEl)) {
          ctrl.setState("copied", true);
        }
      });
    }

    document.addEventListener("keydown", (ev) => {
      if ((ev.ctrlKey || ev.metaKey) && !ev.altKey && ev.key.toLowerCase() === "c") {
        markMatchingCopied();
      }
    });

    // Passive copy listener only updates UI state (never reads/writes clipboard)
    document.addEventListener("copy", () => {
      markMatchingCopied();
    });

    document.addEventListener("selectionchange", () => {
      controllers.forEach((ctrl) => {
        const matched = selectionMatchesElement(ctrl.targetEl);
        if (ctrl.state === "selected" && !matched) {
          ctrl.setState("idle", false);
        } else if (ctrl.state === "idle" && matched) {
          ctrl.setState("selected", false);
        }
      });
    });
  }

  /* ------------------------------------------------------------------------
     2. Mobile Navigation Drawer & Section Scroll-Spy
     ------------------------------------------------------------------------ */
  function initNavigation() {
    const menuBtn = document.getElementById("mobile-menu-btn");
    const nav = document.getElementById("primary-nav");
    const navLinks = document.querySelectorAll(".nav-link");

    if (menuBtn && nav) {
      menuBtn.addEventListener("click", () => {
        const isOpen = nav.classList.toggle("is-open");
        menuBtn.setAttribute("aria-expanded", String(isOpen));
        menuBtn.textContent = isOpen ? "Close" : "Menu";
      });

      navLinks.forEach((link) => {
        link.addEventListener("click", () => {
          if (nav.classList.contains("is-open")) {
            nav.classList.remove("is-open");
            menuBtn.setAttribute("aria-expanded", "false");
            menuBtn.textContent = "Menu";
          }
        });
      });
    }

    if ("IntersectionObserver" in window) {
      const sectionIds = [
        "smooth-curve",
        "high-elo",
        "hardware-math",
        "calculator",
        "drift-cycle",
        "architecture",
        "trust-guarantees"
      ];
      const SPY_ALIAS = { "high-elo": "smooth-curve" };
      const sections = sectionIds
        .map((id) => document.getElementById(id))
        .filter(Boolean);

      const spy = new IntersectionObserver(
        (entries) => {
          entries.forEach((entry) => {
            if (!entry.isIntersecting) return;
            const targetId = SPY_ALIAS[entry.target.id] || entry.target.id;
            const activeHref = `#${targetId}`;
            navLinks.forEach((link) => {
              link.classList.toggle("is-active", link.getAttribute("href") === activeHref);
            });
          });
        },
        { rootMargin: "-25% 0px -60% 0px", threshold: 0.02 }
      );

      sections.forEach((sec) => spy.observe(sec));
    }
  }

  /* ------------------------------------------------------------------------
     3. Section 02: Interactive 4-Step Configuration Drift Cycle
     ------------------------------------------------------------------------ */
  const DRIFT_VECTORS = [
    {
      title: "Driver & Windows Updates",
      action:
        "You install a fresh GPU driver and reboot after a monthly Windows 11 update.",
      mutation:
        "Windows turns background game recording back on and resets low-latency display flags.",
      symptom:
        "Heavier mouse response and random micro-stutters during multi-smoke executes.",
      auditLog:
        "Highlights the drifted setting on launch so you can preview and restore your baseline in one click."
    },
    {
      title: "Flashing Motherboard BIOS",
      action:
        "You update your motherboard BIOS for stability or CPU microcode fixes.",
      mutation:
        "Resetting BIOS drops your DDR5 RAM back to 4800 MT/s stock speed and turns off GPU Resizable BAR.",
      symptom:
        "1% lows can drop 15% to 25% during 5v5 executes while Windows boots and looks completely normal.",
      auditLog:
        "Reads your actual RAM speed and Resizable BAR status on launch and flags both right away."
    },
    {
      title: "Downloaded \"FPS Boost\" Scripts",
      action:
        "You run a popular batch script or registry pack from YouTube or Reddit.",
      mutation:
        "The script disables Xbox Game Bar on Dual-CCD Ryzen X3D chips and locks your NVMe SSD onto a single CPU core.",
      symptom:
        "CS2 spills off the fast 3D V-Cache cores and stutters harder than a clean Windows install.",
      auditLog:
        "Protects Ryzen X3D core parking and multi-core NVMe health automatically instead of applying blind registry edits."
    },
    {
      title: "Moving Cables to a Desk Hub",
      action:
        "You tidy up desk cables by plugging your USB headset and mouse dongle into the same monitor or desk hub.",
      mutation:
        "Your wireless mouse receiver now shares hub traffic with continuous headset audio instead of using a direct rear port.",
      symptom:
        "Flicks that land inconsistently and +/- 120 us of polling jitter that no Windows setting can fix.",
      auditLog:
        "Maps your USB hub hops, flags shared headset/mouse hubs, and verifies smoothness in the built-in Mouse Bench."
    }
  ];

  function initDriftCycle() {
    const stepBtns = Array.from(document.querySelectorAll("[data-drift-idx]"));
    const titleEl = document.getElementById("drift-panel-title");
    const actionEl = document.getElementById("drift-user-action");
    const mutationEl = document.getElementById("drift-silent-mutation");
    const symptomEl = document.getElementById("drift-symptom-text");
    const logEl = document.getElementById("drift-audit-log");

    if (!stepBtns.length || !titleEl) return;

    let currentIdx = 0;

    function selectVector(index, focusTab = false) {
      currentIdx = (index + DRIFT_VECTORS.length) % DRIFT_VECTORS.length;
      const item = DRIFT_VECTORS[currentIdx];

      stepBtns.forEach((btn, idx) => {
        const active = idx === currentIdx;
        btn.classList.toggle("is-active", active);
        btn.setAttribute("aria-selected", String(active));
        if (active && focusTab) btn.focus();
      });

      titleEl.textContent = item.title;
      if (actionEl) actionEl.textContent = item.action;
      if (mutationEl) mutationEl.textContent = item.mutation;
      if (symptomEl) symptomEl.textContent = item.symptom;
      if (logEl) logEl.textContent = item.auditLog;
    }

    stepBtns.forEach((btn, idx) => {
      btn.addEventListener("click", () => selectVector(idx));
      btn.addEventListener("keydown", (ev) => {
        if (ev.key === "ArrowDown" || ev.key === "ArrowRight") {
          ev.preventDefault();
          selectVector(idx + 1, true);
        } else if (ev.key === "ArrowUp" || ev.key === "ArrowLeft") {
          ev.preventDefault();
          selectVector(idx - 1, true);
        }
      });
    });
  }

  /* ------------------------------------------------------------------------
     4. Section 05: CS2 Mouse Saturation & Frame Budget Calculator
     ------------------------------------------------------------------------ */
  function buildVerdict(state, frameMs, cadenceUs, speedIps, speedCms, pollsPerFrame) {
    const { monitorHz, dpi, pollHz } = state;

    // Case A: Extreme 8000 Hz CPU overhead check
    if (pollHz === 8000) {
      if (speedIps > 3.0) {
        const dpiScale = 1600 / dpi;
        return {
          tone: "warn",
          tagClass: "tag--warn",
          tagText: "WARN // UNDER-SATURATED + CPU LOAD",
          title: "8000 Hz Barely Saturates & Adds Heavy CPU Load",
          text:
            `At ${dpi} DPI, 8000 Hz needs ${speedIps.toFixed(2)} in/s (${speedCms.toFixed(1)} cm/s) of continuous hand speed just to keep sending updates. During slow rifle micro-adjustments, your mouse drops well below 8000 Hz while your CPU still absorbs heavy USB overhead that can hurt CS2 1% lows. Drop to 2000 Hz${dpi < 1600 ? ` and raise DPI to 1600 (divide CS2 sensitivity by ${dpiScale} for the exact same feel)` : ""}.`
        };
      }
      return {
        tone: "caution",
        tagClass: "tag--amber",
        tagText: "CAUTION // HIGH CPU OVERHEAD",
        title: "8000 Hz Saturates at 3200 DPI, But Watch CS2 1% Lows",
        text:
          `At ${dpi} DPI, 8000 Hz saturates at ${speedIps.toFixed(2)} in/s (${speedCms.toFixed(1)} cm/s), sending ${pollsPerFrame.toFixed(1)} updates per ${frameMs.toFixed(2)} ms frame. However, 8,000 USB interrupts per second add heavy CPU work during chaotic CS2 site executes. Test 2000 Hz vs 4000 Hz in our built-in Mouse Bench; 2000 Hz usually gives smoother 1% low frametimes.`
      };
    }

    // Case B: Severe low-DPI under-saturation
    if (speedIps >= 5.0) {
      const sensDivisor = 1600 / dpi;
      return {
        tone: "warn",
        tagClass: "tag--warn",
        tagText: "WARN // UNDER-SATURATED",
        title: `${pollHz} Hz Is Starved for Movement at ${dpi} DPI`,
        text:
          `At ${dpi} DPI, you have to swipe at ${speedIps.toFixed(2)} in/s (${speedCms.toFixed(1)} cm/s) or faster to actually reach ${pollHz} Hz. During slow AWP holds and rifle micro-corrections (0.8-2.0 in/s), the sensor simply does not generate enough dots to fill every ${cadenceUs} us slot. Either step down to 1000-2000 Hz, or switch to 1600 DPI and divide your CS2 sensitivity by ${sensDivisor} (same cm/360, ${sensDivisor}x smoother saturation).`
      };
    }

    // Case C: Moderate saturation threshold
    if (speedIps >= 2.2) {
      if (pollHz === 4000 && monitorHz <= 240) {
        return {
          tone: "caution",
          tagClass: "tag--amber",
          tagText: "DIMINISHING RETURNS",
          title: `2000 Hz Makes More Sense on a ${monitorHz} Hz Monitor`,
          text:
            `Your ${monitorHz} Hz display refreshes every ${frameMs.toFixed(2)} ms. Running 4000 Hz packs ${pollsPerFrame.toFixed(1)} mouse updates into every single frame while requiring ${speedIps.toFixed(2)} in/s (${speedCms.toFixed(1)} cm/s) to saturate. Stepping down to 2000 Hz cuts CPU USB work in half and saturates effortlessly at ${(2000 / dpi).toFixed(2)} in/s.`
        };
      }
      if (pollHz === 4000) {
        return {
          tone: "pass",
          tagClass: "tag--amber",
          tagText: "VIABLE // DIRECT PORT REQUIRED",
          title: `4000 Hz Works on ${monitorHz} Hz - Use a Direct Rear USB Port`,
          text:
            `At ${dpi} DPI on a ${monitorHz} Hz (${frameMs.toFixed(2)} ms) monitor, 4000 Hz saturates during active tracking and flicks (${speedIps.toFixed(2)} in/s / ${speedCms.toFixed(1)} cm/s), though slow micro-holds sit closer to 1600-3000 Hz. Plug the dongle straight into a rear motherboard port, or drop to 2000 Hz (1.25 in/s saturation) for zero wasted CPU cycles.`
        };
      }
      return {
        tone: "caution",
        tagClass: "tag--amber",
        tagText: "MODERATE THRESHOLD",
        title: `${pollHz} Hz at ${dpi} DPI Saturates on Medium Swipes`,
        text:
          `Requires ${speedIps.toFixed(2)} in/s (${speedCms.toFixed(1)} cm/s) to fully saturate ${cadenceUs} us updates across your ${frameMs.toFixed(2)} ms frame window. Totally playable as-is, or double your mouse DPI to ${dpi * 2} and halve your CS2 sensitivity to cut the threshold in half to ${(speedIps / 2).toFixed(2)} in/s.`
      };
    }

    // Case D: 4000 Hz at 3200 DPI
    if (pollHz === 4000) {
      if (monitorHz >= 360) {
        return {
          tone: "pass",
          tagClass: "tag--pass",
          tagText: "PASS // FULLY SATURATED",
          title: `Clean 4000 Hz Saturation for ${monitorHz} Hz Play`,
          text:
            `At 3200 DPI, 4000 Hz saturates at just ${speedIps.toFixed(2)} in/s (${speedCms.toFixed(1)} cm/s), feeding ${pollsPerFrame.toFixed(1)} fresh input updates per ${frameMs.toFixed(2)} ms frame. Keep your wireless receiver on a direct rear motherboard USB port and verify low jitter in our built-in Mouse Bench.`
        };
      }
      return {
        tone: "caution",
        tagClass: "tag--amber",
        tagText: "PASS // 2000 HZ ALSO GREAT",
        title: `Clean Saturation, Though 2000 Hz Covers ${monitorHz} Hz Easily`,
        text:
          `3200 DPI saturates 4000 Hz at ${speedIps.toFixed(2)} in/s (${speedCms.toFixed(1)} cm/s), but a ${monitorHz} Hz (${frameMs.toFixed(2)} ms) monitor already gets ${(2000 / monitorHz).toFixed(1)} updates per frame at 2000 Hz with half the CPU work and double the wireless battery life.`
      };
    }

    // Case E: 2000 Hz at 1600 or 3200 DPI -> The Universal CS2 Sweet Spot
    if (pollHz === 2000) {
      return {
        tone: "pass",
        tagClass: "tag--pass",
        tagText: "SWEET SPOT",
        title: "Practical CS2 Sweet Spot",
        text:
          `At ${dpi} DPI, 2000 Hz saturates at ${speedIps.toFixed(2)} in/s (${speedCms.toFixed(1)} cm/s), so even slow rifle micro-adjustments get full 0.5 ms updates (${pollsPerFrame.toFixed(2)} per ${frameMs.toFixed(2)} ms frame) without the extra CPU load of 4000 or 8000 Hz.`
      };
    }

    // Case F: 1000 Hz
    if (monitorHz >= 360) {
      return {
        tone: "pass",
        tagClass: "tag--pass",
        tagText: "PASS // ROCK SOLID",
        title: `Rock-Solid 1000 Hz - 2000 Hz Pairs Even Better With ${monitorHz} Hz`,
        text:
          `1000 Hz (1.0 ms spacing) saturates effortlessly at ${speedIps.toFixed(2)} in/s (${speedCms.toFixed(1)} cm/s) with almost zero CPU cost, giving ${pollsPerFrame.toFixed(2)} updates per ${frameMs.toFixed(2)} ms frame. If your mouse supports 2000 Hz on a direct rear port, stepping up to 2000 Hz cuts update spacing in half with minimal CPU overhead.`
      };
    }

    return {
      tone: "pass",
      tagClass: "tag--pass",
      tagText: "PASS // VERIFIED BASELINE",
      title: "Clean 1000 Hz Saturation & Ultra-Low Overhead",
      text:
        `At ${dpi} DPI on a ${monitorHz} Hz (${frameMs.toFixed(2)} ms) monitor, 1000 Hz saturates at ${speedIps.toFixed(2)} in/s (${speedCms.toFixed(1)} cm/s) and feeds ${pollsPerFrame.toFixed(2)} updates per frame with near-zero CPU overhead. Moving to 2000 Hz is a nice bonus; 4000+ Hz is unnecessary here.`
    };
  }

  function initCalculator() {
    const paramBtns = Array.from(document.querySelectorAll(".seg-btn[data-calc-param]"));
    if (!paramBtns.length) return;

    const state = {
      monitorHz: 360,
      dpi: 1600,
      pollHz: 2000
    };

    const frameMsEl = document.getElementById("out-frame-ms");
    const pollsFrameEl = document.getElementById("out-packets-per-frame");
    const cadenceUsEl = document.getElementById("out-cadence-us");
    const cadenceMsEl = document.getElementById("out-cadence-ms");
    const speedIpsEl = document.getElementById("out-speed-ips");
    const speedCmsEl = document.getElementById("out-speed-cms");
    const verdictPanelEl = document.getElementById("out-verdict-panel");
    const verdictTitleEl = document.getElementById("out-verdict-title");
    const verdictTextEl = document.getElementById("out-verdict-text");

    function renderCalculator() {
      const frameMs = 1000 / state.monitorHz;
      const pollsPerFrame = state.pollHz / state.monitorHz;
      const cadenceUs = Math.round(1000000 / state.pollHz);
      const cadenceMs = 1000 / state.pollHz;
      const speedIps = state.pollHz / state.dpi;
      const speedCms = speedIps * 2.54;

      if (frameMsEl) frameMsEl.textContent = frameMs.toFixed(2);
      if (pollsFrameEl) pollsFrameEl.textContent = `${pollsPerFrame.toFixed(2)} USB polls / frame`;
      if (cadenceUsEl) cadenceUsEl.textContent = String(cadenceUs);
      if (cadenceMsEl) cadenceMsEl.textContent = `${cadenceMs.toFixed(3)} ms interval`;
      if (speedIpsEl) speedIpsEl.textContent = speedIps.toFixed(2);
      if (speedCmsEl) speedCmsEl.textContent = `${speedCms.toFixed(2)} cm/s to saturate`;

      const verdict = buildVerdict(state, frameMs, cadenceUs, speedIps, speedCms, pollsPerFrame);
      if (verdictPanelEl) {
        verdictPanelEl.classList.remove("is-warn", "is-caution");
        if (verdict.tone === "warn") verdictPanelEl.classList.add("is-warn");
        if (verdict.tone === "caution") verdictPanelEl.classList.add("is-caution");
      }
      if (verdictTitleEl) verdictTitleEl.textContent = verdict.title;
      if (verdictTextEl) verdictTextEl.textContent = verdict.text;
    }

    paramBtns.forEach((btn) => {
      btn.addEventListener("click", () => {
        const param = btn.getAttribute("data-calc-param");
        const val = Number(btn.getAttribute("data-val"));
        if (!param || !Number.isFinite(val)) return;

        state[param] = val;

        const groupBtns = paramBtns.filter((b) => b.getAttribute("data-calc-param") === param);
        groupBtns.forEach((b) => {
          const selected = b === btn;
          b.classList.toggle("is-selected", selected);
          b.setAttribute("aria-checked", String(selected));
        });

        renderCalculator();
      });

      btn.addEventListener("keydown", (ev) => {
        if (ev.key !== "ArrowRight" && ev.key !== "ArrowLeft") return;
        ev.preventDefault();
        const param = btn.getAttribute("data-calc-param");
        const groupBtns = paramBtns.filter((b) => b.getAttribute("data-calc-param") === param);
        const curIdx = groupBtns.indexOf(btn);
        const delta = ev.key === "ArrowRight" ? 1 : -1;
        const nextBtn = groupBtns[(curIdx + delta + groupBtns.length) % groupBtns.length];
        if (nextBtn) {
          nextBtn.focus();
          nextBtn.click();
        }
      });
    });

    renderCalculator();
  }

  /* ------------------------------------------------------------------------
     Boot Controller
     ------------------------------------------------------------------------ */
  document.addEventListener("DOMContentLoaded", () => {
    initSelectButtons();
    initNavigation();
    initDriftCycle();
    initCalculator();
  });
})();
