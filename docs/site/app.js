/* HARDSLATE // LITE - Static Site Interactivity
 * Zero external dependencies. 100% 7-bit ASCII clean.
 */

(function () {
  'use strict';

  /* 1. MOBILE NAVIGATION TOGGLE */
  var navToggle = document.getElementById('nav-toggle');
  var mainNav = document.getElementById('main-nav');

  if (navToggle && mainNav) {
    navToggle.addEventListener('click', function () {
      var expanded = navToggle.getAttribute('aria-expanded') === 'true';
      navToggle.setAttribute('aria-expanded', String(!expanded));
      mainNav.classList.toggle('is-open', !expanded);
    });

    mainNav.querySelectorAll('a').forEach(function (link) {
      link.addEventListener('click', function () {
        navToggle.setAttribute('aria-expanded', 'false');
        mainNav.classList.remove('is-open');
      });
    });
  }

  /* 2. CLIPBOARD COPY & INSPECT DRAWER */
  function copyTextToClipboard(text) {
    if (navigator.clipboard && window.isSecureContext) {
      return navigator.clipboard.writeText(text);
    }
    return new Promise(function (resolve, reject) {
      var area = document.createElement('textarea');
      area.value = text;
      area.setAttribute('readonly', '');
      area.style.position = 'fixed';
      area.style.left = '-9999px';
      document.body.appendChild(area);
      area.select();
      try {
        var ok = document.execCommand('copy');
        document.body.removeChild(area);
        if (ok) {
          resolve();
        } else {
          reject(new Error('Copy command failed'));
        }
      } catch (err) {
        document.body.removeChild(area);
        reject(err);
      }
    });
  }

  function wireCopyButton(buttonId, defaultLabel, copiedLabel) {
    var btn = document.getElementById(buttonId);
    if (!btn) return;
    var targetId = btn.getAttribute('data-copy-target');
    var labelEl = btn.querySelector('.copy-btn-label') || btn;
    var timer = null;

    btn.addEventListener('click', function () {
      var codeEl = document.getElementById(targetId);
      if (!codeEl) return;
      var text = codeEl.textContent.trim();

      copyTextToClipboard(text).then(function () {
        labelEl.textContent = copiedLabel;
        btn.classList.add('is-copied');
        if (timer) window.clearTimeout(timer);
        timer = window.setTimeout(function () {
          labelEl.textContent = defaultLabel;
          btn.classList.remove('is-copied');
        }, 2000);
      }).catch(function () {
        labelEl.textContent = 'SELECT & CTRL+C';
        if (timer) window.clearTimeout(timer);
        timer = window.setTimeout(function () {
          labelEl.textContent = defaultLabel;
        }, 2200);
      });
    });
  }

  wireCopyButton('copy-command-btn', 'COPY COMMAND', 'COPIED TO CLIPBOARD');
  wireCopyButton('copy-inspect-btn', 'COPY', 'COPIED');

  var inspectToggle = document.getElementById('inspect-toggle');
  var inspectDrawer = document.getElementById('inspect-drawer');
  if (inspectToggle && inspectDrawer) {
    inspectToggle.addEventListener('click', function () {
      var isOpen = inspectToggle.getAttribute('aria-expanded') === 'true';
      inspectToggle.setAttribute('aria-expanded', String(!isOpen));
      inspectDrawer.hidden = isOpen;
      inspectToggle.textContent = isOpen
        ? 'Show Notepad inspection command'
        : 'Hide Notepad inspection command';
    });
  }

  /* 3. INTERACTIVE 4-STAGE CONFIGURATION DRIFT CYCLE */
  var driftData = [
    {
      code: 'DRIFT VECTOR 01 // OS PATCHING',
      title: 'Windows Updates Silently Overwrite Tuning',
      breaks: 'Monthly cumulative updates silently reset active power plan GUIDs, re-enable Game DVR background capture, overwrite MMCSS priority profiles, and re-arm scheduled telemetry tasks without warning.',
      fix: 'Re-running the read-only intake detects exact registry, power, and service deltas against your hardware profile in ~0.3s. Only drifted branches are re-converged after you review the PREVIEW (-WHATIF) diff.',
      impact: 'IMPACT: +1.5 to 4.0 ms P99 frame-time spikes',
      target: 'AUDIT TARGET: PowrProf / MMCSS / Scheduled Tasks'
    },
    {
      code: 'DRIFT VECTOR 02 // FIRMWARE RESETS',
      title: 'BIOS Flashes Wipe XMP, EXPO & ReBAR',
      breaks: 'Updating AGESA or motherboard firmware resets memory back to JEDEC 4800 MT/s defaults, turns off Resizable BAR, and restores aggressive C-state power gating that causes 6 ms wake stalls mid-spray.',
      fix: 'SMBIOS Type 17 and NVML telemetry immediately flag degraded RAM clocks and disabled ReBAR in your physical briefing, so you fix firmware regressions before queuing FACEIT.',
      impact: 'IMPACT: -15% to -25% 1% Low FPS drop',
      target: 'AUDIT TARGET: SMBIOS Type 17 / NVML / PCIe ReBAR'
    },
    {
      code: 'DRIFT VECTOR 03 // BLIND SCRIPTING',
      title: 'Generic Tweak Packs Break X3D & Input Queues',
      breaks: 'One-size-fits-all tweak packs strip Xbox Game Bar (breaking amd3dvcache.sys Dual-CCD parking for a +65 ns fabric penalty), zero out SystemResponsiveness (starving csrss.exe raw input), or choke NVMe queues.',
      fix: 'HARDSLATE Lite compiles a hardware-specific JSON profile: preserving GameBar on Dual-CCD X3D rigs, enforcing safe SystemResponsiveness=20% with Games=Medium/2, and backing every change with symmetrical ROLLBACK.',
      impact: 'IMPACT: +65 ns CCD hop / erratic mouse feel',
      target: 'AUDIT TARGET: CPU Topology / amd3dvcache / MMCSS'
    },
    {
      code: 'DRIFT VECTOR 04 // PERIPHERAL RE-ROUTING',
      title: 'USB Hub & Cable Changes Add Bus Contention',
      breaks: 'Plugging a wireless mouse dongle into a monitor USB hub, desk passthrough, or secondary ASMedia controller adds hop depth and forces mouse packets to fight USB headsets and RGB controllers for bandwidth.',
      fix: 'CfgMgr32 enumerates your full USB device tree on every intake, measuring exact hop depth and flagging shared hubs so your mouse stays on a dedicated 1-hop motherboard xHCI root port.',
      impact: 'IMPACT: Polling jitter & dropped 2K/4K packets',
      target: 'AUDIT TARGET: CfgMgr32 / xHCI Root Port Map'
    }
  ];

  var currentDrift = 0;
  var driftTabs = Array.prototype.slice.call(document.querySelectorAll('.drift-tab'));
  var driftPanel = document.getElementById('drift-detail-panel');
  var driftCodeEl = document.getElementById('drift-detail-code');
  var driftTitleEl = document.getElementById('drift-detail-title');
  var driftBreakEl = document.getElementById('drift-detail-break');
  var driftFixEl = document.getElementById('drift-detail-fix');
  var driftMetricsEl = document.getElementById('drift-detail-metrics');
  var driftCounterEl = document.getElementById('drift-counter');
  var driftPrevBtn = document.getElementById('drift-prev');
  var driftNextBtn = document.getElementById('drift-next');

  function renderDrift(index) {
    currentDrift = (index + driftData.length) % driftData.length;
    var item = driftData[currentDrift];

    driftTabs.forEach(function (tab, idx) {
      var active = idx === currentDrift;
      tab.classList.toggle('is-active', active);
      tab.setAttribute('aria-selected', String(active));
    });

    if (driftPanel) driftPanel.setAttribute('aria-labelledby', 'drift-tab-' + currentDrift);
    if (driftCodeEl) driftCodeEl.textContent = item.code;
    if (driftTitleEl) driftTitleEl.textContent = item.title;
    if (driftBreakEl) driftBreakEl.textContent = item.breaks;
    if (driftFixEl) driftFixEl.textContent = item.fix;
    if (driftCounterEl) driftCounterEl.textContent = (currentDrift + 1) + ' / ' + driftData.length;
    if (driftMetricsEl) {
      driftMetricsEl.innerHTML =
        '<span>' + item.impact + '</span>' +
        '<span>' + item.target + '</span>';
    }
  }

  driftTabs.forEach(function (tab) {
    tab.addEventListener('click', function () {
      var idx = parseInt(tab.getAttribute('data-drift-index'), 10);
      if (!isNaN(idx)) renderDrift(idx);
    });
  });

  if (driftPrevBtn) {
    driftPrevBtn.addEventListener('click', function () {
      renderDrift(currentDrift - 1);
    });
  }

  if (driftNextBtn) {
    driftNextBtn.addEventListener('click', function () {
      renderDrift(currentDrift + 1);
    });
  }

  /* 4. INTERACTIVE CS2 MOUSE SATURATION & FRAME BUDGET CALCULATOR */
  var hzInput = document.getElementById('calc-hz');
  var hzRange = document.getElementById('calc-hz-range');
  var hzDisplay = document.getElementById('calc-hz-display');

  var dpiInput = document.getElementById('calc-dpi');
  var dpiRange = document.getElementById('calc-dpi-range');
  var dpiDisplay = document.getElementById('calc-dpi-display');

  var pollSelect = document.getElementById('calc-poll');
  var pollDisplay = document.getElementById('calc-poll-display');

  var outFrameMs = document.getElementById('out-frame-ms');
  var outSpikeFrames = document.getElementById('out-spike-frames');
  var outPollUs = document.getElementById('out-poll-us');
  var outPollsFrame = document.getElementById('out-polls-frame');
  var outSatIps = document.getElementById('out-sat-ips');
  var outSatCms = document.getElementById('out-sat-cms');
  var outSatTier = document.getElementById('out-sat-tier');
  var satProgress = document.getElementById('sat-progressbar');
  var satMeterFill = document.getElementById('sat-meter-fill');

  var verdictBox = document.getElementById('calc-verdict-box');
  var verdictBadge = document.getElementById('calc-verdict-badge');
  var verdictFormula = document.getElementById('calc-verdict-formula');
  var verdictText = document.getElementById('calc-verdict-text');

  var presetButtons = Array.prototype.slice.call(document.querySelectorAll('.preset-btn'));

  function clamp(val, min, max) {
    if (isNaN(val)) return min;
    return Math.min(Math.max(val, min), max);
  }

  function syncPresetHighlight(targetId, value) {
    presetButtons.forEach(function (btn) {
      if (btn.getAttribute('data-target') === targetId) {
        var btnVal = Number(btn.getAttribute('data-value'));
        btn.classList.toggle('is-selected', btnVal === value);
      }
    });
  }

  function updateCalculator() {
    if (!hzInput || !dpiInput || !pollSelect) return;

    var hz = clamp(parseFloat(hzInput.value), 60, 600);
    var dpi = clamp(parseFloat(dpiInput.value), 100, 6400);
    var poll = clamp(parseFloat(pollSelect.value), 125, 8000);

    if (hzDisplay) hzDisplay.textContent = Math.round(hz) + ' Hz';
    if (dpiDisplay) dpiDisplay.textContent = Math.round(dpi) + ' DPI';
    if (pollDisplay) pollDisplay.textContent = Math.round(poll) + ' Hz';

    syncPresetHighlight('calc-hz', Math.round(hz));
    syncPresetHighlight('calc-dpi', Math.round(dpi));
    syncPresetHighlight('calc-poll', Math.round(poll));

    var frameMs = 1000 / hz;
    var spikeFrames = 6.0 / frameMs;
    var pollUs = 1000000 / poll;
    var pollsPerFrame = poll / hz;
    var satIps = poll / dpi;
    var satCms = satIps * 2.54;

    if (outFrameMs) outFrameMs.textContent = frameMs.toFixed(2) + ' ms';
    if (outSpikeFrames) outSpikeFrames.textContent = '6 ms stall = ' + spikeFrames.toFixed(2) + ' frames';
    if (outPollUs) outPollUs.innerHTML = Math.round(pollUs) + ' &micro;s';
    if (outPollsFrame) outPollsFrame.textContent = pollsPerFrame.toFixed(2) + ' polls / frame';
    if (outSatIps) outSatIps.textContent = satIps.toFixed(2) + ' in/s';
    if (outSatCms) outSatCms.textContent = satCms.toFixed(2) + ' cm/s to saturate';

    /* Meter percentage: 0 to 6.0 in/s scale */
    var meterPct = Math.min(100, Math.round((satIps / 6.0) * 100));
    if (satProgress) satProgress.setAttribute('aria-valuenow', String(meterPct));
    if (satMeterFill) satMeterFill.style.width = Math.max(6, meterPct) + '%';

    /* Tactical verdict logic */
    var tierText = '';
    var badgeText = '';
    var badgeClass = 'badge badge-sage';
    var boxClass = 'verdict-box';
    var fillColor = 'var(--sage)';
    var ipsClass = 'readout-val mono text-sage';
    var message = '';

    if (poll < 1000) {
      tierText = 'LOW POLLING CEILING';
      badgeText = 'SUB-1000 HZ BOTTLENECK';
      badgeClass = 'badge badge-crimson';
      boxClass = 'verdict-box verdict-crimson';
      fillColor = 'var(--crimson)';
      ipsClass = 'readout-val mono text-crimson';
      message = 'At ' + Math.round(poll) + ' Hz (' + Math.round(pollUs) + ' us cadence), your mouse updates slower than modern competitive standards. Raise polling to at least 1000 Hz to cut input jitter on ' + Math.round(hz) + ' Hz displays.';
    } else if (satIps <= 1.5 && poll <= 2000) {
      tierText = 'EASY SATURATION';
      badgeText = 'OPTIMAL PAIRING';
      badgeClass = 'badge badge-sage';
      boxClass = 'verdict-box';
      fillColor = 'var(--sage)';
      ipsClass = 'readout-val mono text-sage';
      message = 'Clean saturation during slow CS2 micro-adjustments (' + satIps.toFixed(2) + ' in/s threshold) with modest USB interrupt overhead. Keep the receiver on a 1-hop motherboard xHCI root port and verify with the WM_INPUT bench.';
    } else if (satIps <= 2.75 && poll <= 4000) {
      tierText = 'MODERATE SATURATION';
      badgeText = 'HIGH-RATE TRADEOFF';
      badgeClass = 'badge badge-amber';
      boxClass = 'verdict-box verdict-amber';
      fillColor = 'var(--amber)';
      ipsClass = 'readout-val mono text-amber';
      message = 'Saturates cleanly during tracking and flicks (' + satIps.toFixed(2) + ' in/s), though slow pixel micro-adjustments will dip below ' + Math.round(poll) + ' Hz. Requires a clean 1-hop root USB port and healthy CS2 frame pacing (' + frameMs.toFixed(2) + ' ms budget).';
    } else if (poll === 8000 && satIps <= 2.75) {
      tierText = 'HIGH USB OVERHEAD';
      badgeText = 'VERIFY CPU IMPACT';
      badgeClass = 'badge badge-amber';
      boxClass = 'verdict-box verdict-amber';
      fillColor = 'var(--amber)';
      ipsClass = 'readout-val mono text-amber';
      message = 'DPI is high enough to feed 8000 Hz (' + satIps.toFixed(2) + ' in/s), but 125 us USB interrupts add measurable CPU overhead in CS2. Benchmark 2000 Hz vs 8000 Hz with WM_INPUT to confirm P99 frame times stay inside ' + frameMs.toFixed(2) + ' ms.';
    } else {
      tierText = 'UNDERSATURATED MICRO-AIM';
      badgeText = 'RAISE DPI OR LOWER HZ';
      badgeClass = 'badge badge-crimson';
      boxClass = 'verdict-box verdict-crimson';
      fillColor = 'var(--crimson)';
      ipsClass = 'readout-val mono text-crimson';
      message = 'Needs ' + satIps.toFixed(2) + ' in/s (' + satCms.toFixed(1) + ' cm/s) just to hit ' + Math.round(poll) + ' Hz. During fine CS2 head-level micro-adjustments your sensor will not saturate this polling rate. Step up to 1600+ DPI (and halve in-game sensitivity) or drop to 1000-2000 Hz.';
    }

    if (outSatTier) outSatTier.textContent = tierText;
    if (satMeterFill) satMeterFill.style.backgroundColor = fillColor;
    if (outSatIps) outSatIps.className = ipsClass;
    if (verdictBox) verdictBox.className = boxClass;
    if (verdictBadge) {
      verdictBadge.className = badgeClass;
      verdictBadge.textContent = badgeText;
    }
    if (verdictFormula) {
      verdictFormula.textContent = Math.round(poll) + ' Hz / ' + Math.round(dpi) + ' DPI = ' + satIps.toFixed(2) + ' in/s';
    }
    if (verdictText) verdictText.textContent = message;
  }

  if (hzRange && hzInput) {
    hzRange.addEventListener('input', function () {
      hzInput.value = hzRange.value;
      updateCalculator();
    });
    hzInput.addEventListener('input', function () {
      hzRange.value = clamp(parseFloat(hzInput.value), 60, 600);
      updateCalculator();
    });
  }

  if (dpiRange && dpiInput) {
    dpiRange.addEventListener('input', function () {
      dpiInput.value = dpiRange.value;
      updateCalculator();
    });
    dpiInput.addEventListener('input', function () {
      dpiRange.value = clamp(parseFloat(dpiInput.value), 100, 6400);
      updateCalculator();
    });
  }

  if (pollSelect) {
    pollSelect.addEventListener('change', updateCalculator);
  }

  presetButtons.forEach(function (btn) {
    btn.addEventListener('click', function () {
      var target = btn.getAttribute('data-target');
      var val = btn.getAttribute('data-value');
      if (target === 'calc-hz' && hzInput && hzRange) {
        hzInput.value = val;
        hzRange.value = val;
      } else if (target === 'calc-dpi' && dpiInput && dpiRange) {
        dpiInput.value = val;
        dpiRange.value = val;
      } else if (target === 'calc-poll' && pollSelect) {
        pollSelect.value = val;
      }
      updateCalculator();
    });
  });

  /* Initialize views */
  renderDrift(0);
  updateCalculator();
})();
