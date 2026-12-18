/* ==========================================================================
   HARDSLATE - Vanilla ES6 Client-Side Interactive Telemetry Controller
   Zero external runtime dependencies. 100% static GitHub Pages / cPanel ready.
   ========================================================================== */

(() => {
  "use strict";

  /* ------------------------------------------------------------------------
     1. Clipboard Copy & Tactical Toast Feedback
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
    }, 2600);
  }

  async function writeClipboardText(text) {
    if (navigator.clipboard && window.isSecureContext) {
      await navigator.clipboard.writeText(text);
      return true;
    }
    const fallbackArea = document.createElement("textarea");
    fallbackArea.value = text;
    fallbackArea.setAttribute("readonly", "");
    fallbackArea.style.position = "fixed";
    fallbackArea.style.top = "-9999px";
    document.body.appendChild(fallbackArea);
    fallbackArea.select();
    let ok = false;
    try {
      ok = document.execCommand("copy");
    } finally {
      document.body.removeChild(fallbackArea);
    }
    return ok;
  }

  function initClipboardButtons() {
    const copyButtons = document.querySelectorAll("[data-copy-cmd]");
    copyButtons.forEach((btn) => {
      const labelNode = btn.querySelector(".copy-label") || btn.querySelector("span");
      const defaultLabel = labelNode ? labelNode.textContent : btn.textContent;
      let btnResetTimer = null;

      btn.addEventListener("click", async () => {
        const cmd = btn.getAttribute("data-copy-cmd");
        if (!cmd) return;
        try {
          await writeClipboardText(cmd);
          btn.classList.add("is-copied");
          if (labelNode) {
            labelNode.textContent = "COPIED";
          }
          showToast("Copied. Paste into Windows 11 PowerShell to run.");
          if (btnResetTimer) window.clearTimeout(btnResetTimer);
          btnResetTimer = window.setTimeout(() => {
            btn.classList.remove("is-copied");
            if (labelNode) {
              labelNode.textContent = defaultLabel;
            }
          }, 2200);
        } catch (_err) {
          showToast("Select command text and press Ctrl+C to copy.");
        }
      });
    });

    const cmdScroll = document.getElementById("hero-cmd-scroll");
    const cmdText = document.getElementById("hero-cmd-text");
    if (cmdScroll && cmdText) {
      cmdScroll.addEventListener("click", () => {
        const selection = window.getSelection();
        if (!selection) return;
        const range = document.createRange();
        range.selectNodeContents(cmdText);
        selection.removeAllRanges();
        selection.addRange(range);
      });
    }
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
        menuBtn.textContent = isOpen ? "CLOSE" : "MENU";
      });

      navLinks.forEach((link) => {
        link.addEventListener("click", () => {
          if (nav.classList.contains("is-open")) {
            nav.classList.remove("is-open");
            menuBtn.setAttribute("aria-expanded", "false");
            menuBtn.textContent = "MENU";
          }
        });
      });
    }

    if ("IntersectionObserver" in window) {
      const sectionIds = [
        "hardware-math",
        "drift-cycle",
        "architecture",
        "trust-guarantees",
        "calculator"
      ];
      const sections = sectionIds
        .map((id) => document.getElementById(id))
        .filter(Boolean);

      const spy = new IntersectionObserver(
        (entries) => {
          entries.forEach((entry) => {
            if (!entry.isIntersecting) return;
            const activeHref = `#${entry.target.id}`;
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
        "A 15% to 25% drop in 1% low FPS during 5v5 executes while Windows still boots and looks normal.",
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
        "Inconsistent flick timing and +/- 120 us polling jitter that no Windows setting can fix.",
      auditLog:
        "Maps your USB hub hops, flags shared headset/mouse hubs, and verifies smoothness in the built-in Mouse Bench."
    }
  ];

  function initDriftCycle() {
    const stepBtns = Array.from(document.querySelectorAll("[data-drift-idx]"));
    const codeEl = document.getElementById("drift-panel-code");
    const titleEl = document.getElementById("drift-panel-title");
    const badgeEl = document.getElementById("drift-panel-badge");
    const actionEl = document.getElementById("drift-user-action");
    const mutationEl = document.getElementById("drift-silent-mutation");
    const symptomEl = document.getElementById("drift-symptom-text");
    const logEl = document.getElementById("drift-audit-log");
    const prevBtn = document.getElementById("drift-prev-btn");
    const nextBtn = document.getElementById("drift-next-btn");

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

      if (codeEl) codeEl.textContent = item.code;
      titleEl.textContent = item.title;
      if (badgeEl) badgeEl.textContent = item.badge;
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

    if (prevBtn) prevBtn.addEventListener("click", () => selectVector(currentIdx - 1));
    if (nextBtn) nextBtn.addEventListener("click", () => selectVector(currentIdx + 1));
  }

  /* ------------------------------------------------------------------------
     4. Section 03: 3-Stage Architecture Pipeline & 8-Branch Matrix Filter
     ------------------------------------------------------------------------ */
  function initArchitecture() {
    const stageTabs = Array.from(document.querySelectorAll(".stage-tab[data-stage]"));
    const stagePanels = [1, 2, 3].map((n) => document.getElementById(`stage-panel-${n}`));

    function activateStage(stageNum, focusTab = false) {
      stageTabs.forEach((tab) => {
        const active = Number(tab.getAttribute("data-stage")) === stageNum;
        tab.classList.toggle("is-active", active);
        tab.setAttribute("aria-selected", String(active));
        if (active && focusTab) tab.focus();
      });

      stagePanels.forEach((panel, idx) => {
        if (!panel) return;
        panel.classList.toggle("is-active", idx + 1 === stageNum);
      });
    }

    stageTabs.forEach((tab, idx) => {
      tab.addEventListener("click", () => {
        activateStage(Number(tab.getAttribute("data-stage")));
      });
      tab.addEventListener("keydown", (ev) => {
        if (ev.key === "ArrowRight") {
          ev.preventDefault();
          const next = ((idx + 1) % stageTabs.length) + 1;
          activateStage(next, true);
        } else if (ev.key === "ArrowLeft") {
          ev.preventDefault();
          const prev = ((idx - 1 + stageTabs.length) % stageTabs.length) + 1;
          activateStage(prev, true);
        }
      });
    });

    const filterBtns = document.querySelectorAll("[data-branch-filter]");
    const branchCards = document.querySelectorAll(".branch-card[data-branch-cat]");

    filterBtns.forEach((btn) => {
      btn.addEventListener("click", () => {
        const cat = btn.getAttribute("data-branch-filter") || "all";
        filterBtns.forEach((b) => b.classList.toggle("is-active", b === btn));
        branchCards.forEach((card) => {
          const match = cat === "all" || card.getAttribute("data-branch-cat") === cat;
          card.classList.toggle("is-dimmed", !match);
        });
      });
    });
  }

  /* ------------------------------------------------------------------------
     5. Section 05: CS2 Mouse Saturation & Frame Budget Calculator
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

    const summaryEl = document.getElementById("calc-config-summary");
    const frameMsEl = document.getElementById("out-frame-ms");
    const pollsFrameEl = document.getElementById("out-packets-per-frame");
    const cadenceUsEl = document.getElementById("out-cadence-us");
    const cadenceMsEl = document.getElementById("out-cadence-ms");
    const speedIpsEl = document.getElementById("out-speed-ips");
    const speedCmsEl = document.getElementById("out-speed-cms");
    const satDiffEl = document.getElementById("out-sat-difficulty");
    const satBarEl = document.getElementById("out-sat-bar");
    const verdictPanelEl = document.getElementById("out-verdict-panel");
    const verdictTitleEl = document.getElementById("out-verdict-title");
    const verdictTagEl = document.getElementById("out-verdict-tag");
    const verdictTextEl = document.getElementById("out-verdict-text");

    function renderCalculator() {
      const frameMs = 1000 / state.monitorHz;
      const pollsPerFrame = state.pollHz / state.monitorHz;
      const cadenceUs = Math.round(1000000 / state.pollHz);
      const cadenceMs = 1000 / state.pollHz;
      const speedIps = state.pollHz / state.dpi;
      const speedCms = speedIps * 2.54;

      if (summaryEl) {
        summaryEl.textContent = `${state.monitorHz} HZ // ${state.dpi} DPI // ${state.pollHz} HZ`;
      }
      if (frameMsEl) frameMsEl.textContent = frameMs.toFixed(2);
      if (pollsFrameEl) pollsFrameEl.textContent = `${pollsPerFrame.toFixed(2)} USB polls / frame`;
      if (cadenceUsEl) cadenceUsEl.textContent = String(cadenceUs);
      if (cadenceMsEl) cadenceMsEl.textContent = `${cadenceMs.toFixed(3)} ms interval`;
      if (speedIpsEl) speedIpsEl.textContent = speedIps.toFixed(2);
      if (speedCmsEl) speedCmsEl.textContent = `${speedCms.toFixed(2)} cm/s to saturate`;

      // Saturation bar & difficulty label
      const pct = Math.max(6, Math.min(100, (speedIps / 10) * 100));
      if (satBarEl) {
        satBarEl.style.width = `${pct.toFixed(1)}%`;
        if (speedIps <= 1.6) {
          satBarEl.style.backgroundColor = "var(--sage)";
        } else if (speedIps <= 3.5) {
          satBarEl.style.backgroundColor = "var(--amber)";
        } else {
          satBarEl.style.backgroundColor = "var(--crimson)";
        }
      }

      if (satDiffEl) {
        if (speedIps <= 1.6) {
          satDiffEl.textContent = `MICRO-AIM SATURATED (${speedIps.toFixed(2)} IN/S)`;
          satDiffEl.style.color = "var(--sage)";
        } else if (speedIps <= 3.5) {
          satDiffEl.textContent = `ACTIVE TRACKING REQUIRED (${speedIps.toFixed(2)} IN/S)`;
          satDiffEl.style.color = "var(--amber-bright)";
        } else {
          satDiffEl.textContent = `FAST SWIPES ONLY (${speedIps.toFixed(2)} IN/S)`;
          satDiffEl.style.color = "var(--crimson)";
        }
      }

      const verdict = buildVerdict(state, frameMs, cadenceUs, speedIps, speedCms, pollsPerFrame);
      if (verdictPanelEl) {
        verdictPanelEl.classList.remove("is-warn", "is-caution");
        if (verdict.tone === "warn") verdictPanelEl.classList.add("is-warn");
        if (verdict.tone === "caution") verdictPanelEl.classList.add("is-caution");
      }
      if (verdictTitleEl) verdictTitleEl.textContent = verdict.title;
      if (verdictTagEl) {
        verdictTagEl.className = `tag ${verdict.tagClass}`;
        verdictTagEl.textContent = verdict.tagText;
      }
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
    initClipboardButtons();
    initNavigation();
    initDriftCycle();
    initArchitecture();
    initCalculator();
  });
})();
