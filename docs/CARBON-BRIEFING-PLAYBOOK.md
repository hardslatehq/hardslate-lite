# HARDSLATE Lite // Offline Carbon Formula-1 Briefing Playbook

This playbook defines the compile-time Carbon workflow that turns a friend's read-only `intake-<rig>.json` dump into:
1. A plain-English **Physical USB Port, BIOS & Monitor Briefing** tailored to their exact motherboard, peripherals, and silicon.
2. A compiled **`profiles/<codename>.json`** profile conforming to `profiles/profile.schema.json` with zero runtime LLM tokens required on their PC.

---

## 1. End-to-End 3-Step Flow

1. **Friend Runs Step 1 (`~3s`, Zero Mutations):**
   - Friend runs `irm https://raw.githubusercontent.com/hardslatehq/hardslate-lite/main/run.ps1 | iex` in PowerShell and clicks **`1. EXPORT INTAKE JSON`**.
   - Sends `Desktop\intake-<rig>.json` to you.
2. **Offline Carbon Pass (Compile-Time Only):**
   - Drop `intake-<rig>.json` into an Antigravity **Carbon** session with the prompt below.
   - Carbon inspects the full `CfgMgr32` USB hop/parent/sibling graph, `GetLogicalProcessorInformationEx` core/SMT/L3-CCD masks, PCIe link widths, DIMM speeds, NIC driver keys, audio APOs, and CS2 VDF configs.
3. **Friend Loads Compiled Profile & Verifies:**
   - Friend clicks **`2. LOAD PROFILE JSON`**, runs **`DRY-RUN (-WHATIF)`** or **`3. ENFORCE BASELINE`** (as Admin), verifies mouse cadence in **`POLL RATE BENCH`**, and optionally clicks **`SHORTCUT`** to drop a 1-click `HARDSLATE Match Mode Toggle` shortcut onto their Desktop.

---

## 2. Carbon Analysis Prompt Template

```text
Analyze the attached HARDSLATE Lite hardware dump (intake-<rig>.json) from first-principles physics and produce two outputs:

1. FRIEND BRIEFING (Plain-English Checklist):
   - Physical USB Port Moves: Trace usbTopology.devices[] hopDepth, rootControllerName, bridgeWarning, and coResidentSiblings. Tell the player which exact physical USB devices (mouse wireless receiver, keyboard, USB headset/DAC) must move off 2+ hop hubs, monitor hubs, or ASMedia/VIA/Genesys bridges onto a 1-hop direct rear CPU/chipset root port.
   - BIOS & Firmware Actions: Check silicon.microcodeHex (0x12F+ floor on Intel 13th/14th Gen), memory.configuredMTs vs JEDEC (XMP/EXPO check & DIMM slot pairing), gpu.resizableBar.active & pcieCurrentWidth vs pcieMaxWidth, and faceitSecurity (Secure Boot, TPM 2.0, IOMMU/DMA Guard).
   - Monitor, Audio & Mouse Settings: Flag if displays[].ActiveRefreshHz < MaxSupportedHz, flag any virtualDspDetected bloat (Sonar/Nahimic/THX/Voicemeeter), and calculate the exact conservation-of-time optimal mouse polling rate (2000 Hz vs 4000 Hz) for their DPI and CPU topology.

2. COMPILED PROFILE JSON (profiles/<codename>.json):
   - Conform strictly to profiles/profile.schema.json (schemaVersion "1.0.0").
   - Set cpu.architectureClass accurately:
     * IntelHybrid: useMatchPowerPlan=true, matchIdleStateMax=1 (2us C1E), voipAffinityMaskHex = silicon.eCoreMaskHex.
     * AmdSingleCcdX3d (5800X3D/7800X3D/9800X3D): useMatchPowerPlan=false (keep Windows Balanced CPPC).
     * AmdDualCcdX3d (7900X3D/7950X3D/9900X3D/9950X3D): useMatchPowerPlan=false (Runner automatically preserves GameBar + amd3dvcacheSvc while disabling GameDVR capture); pin GPU/xHCI IRQs and voipAffinityMaskHex onto the non-V-Cache frequency CCD (smaller SizeMiB group in silicon.l3Groups[]) off CPU 0 and off SMT siblings!
   - Populate network.desiredProperties using only registry keywords actually present in network.adapters[].currentProperties.
```

---

## 3. Physics & Silicon Guardrails Checked by Carbon

| Subsystem | Critical Trap Prevented |
| :--- | :--- |
| **Dual-CCD Ryzen X3D** | Never disables `UseNexusForGameBarEnabled` or `amd3dvcacheSvc` on `7900X3D`/`7950X3D`/`9900X3D`/`9950X3D`; keeps threads parked on the 96 MiB 3D V-Cache CCD and offloads PCIe IRQs + Discord VOIP to the secondary frequency CCD. |
| **Intel 13th/14th Gen** | Verifies `0x12F+` microcode floor, preserves `0V` Core C6 annealing in Daily Work Mode (`Balanced`), and enforces `IDLESTATEMAX=1` (`2 us` C1E) + `IDLEDISABLE=0` in Match Mode while fencing Discord to E-cores. |
| **USB Polling & Hubs** | Exposes 2-hop internal motherboard hubs, monitor hubs, ASMedia bridges, and USB DACs sharing a secondary hub with a `2000/4000 Hz` wireless mouse dongle. |
| **MMCSS & Timers** | Enforces `SystemResponsiveness=20%` and `Games=Medium/2` so CS2 never starves `dwm.exe` or `csrss.exe` raw mouse input on 6-core and 8-core CPUs, and keeps `GlobalTimerResolutionRequests=0` for Win11 per-process timer isolation. |
| **CS2 Two-Tier Config** | Keeps `autoexec.cfg` writable and chained to `hardslate_prefs.cfg` with synced `cl_crosshairsize` + `cl_crosshair_length`, preserving personal binds, sensitivity, and crosshair across re-enforcements. |
