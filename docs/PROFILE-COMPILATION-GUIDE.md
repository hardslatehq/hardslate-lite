# HARDSLATE // Hardware Profile Compilation Guide

This guide documents the offline profile compilation workflow that transforms a player's read-only `intake-<rig>.json` hardware dump into:
1. A plain-English **Physical USB Port, Firmware & Display Checklist** tailored to their motherboard, peripherals, and processor architecture.
2. A compiled **`profiles/<codename>.json`** profile conforming to `profiles/profile.schema.json` for local enforcement and Match Mode switching.

---

## 1. End-to-End 3-Step Workflow

1. **Step 1 - Export Read-Only Intake (`~0.3s`, Zero Mutations):**
   - Launch `irm https://hardslate.com/hardslate.ps1 | iex` in Windows PowerShell and click **`1. EXPORT INTAKE`**.
   - Share the anonymized `Desktop\intake-<rig>.json` file (all Windows usernames, hostnames, SteamID64s, NIC MAC EUI-64s, and USB device serial numbers are automatically redacted).
2. **Step 2 - Offline Topology & Profile Compilation:**
   - Analyze `intake-<rig>.json` against the subsystem checklist below to generate the player's physical port/BIOS briefing and `profiles/<codename>.json`.
3. **Step 3 - Load Profile, Verify Cadence & Arm Match Mode:**
   - Click **`2. LOAD PROFILE`**, inspect **`PREVIEW (-WHATIF)`**, elevate via **`ELEVATE ADMIN`**, and click **`3. APPLY BASELINE`**.
   - Open **`POLL BENCH`** to verify true conservation-of-time `1000 / 2000 / 4000 Hz` mouse cadence and USB jitter (`+/- us`).
   - Toggle **`MATCH MODE`** (or click **`SHORTCUT`** to place a 1-click toggle on the Desktop) prior to queueing Counter-Strike 2 or FACEIT.

---

## 2. Offline Profile Compilation Specification

```text
Analyze the attached HARDSLATE hardware intake (intake-<rig>.json) from first-principles hardware topology and produce two outputs:

1. PLAYER HARDWARE BRIEFING (Plain-English Checklist):
   - Physical USB Port Routing: Trace usbTopology.devices[] hopDepth, rootControllerName, bridgeWarning, and coResidentSiblings. Specify which physical USB devices (wireless mouse receiver, keyboard, USB audio DAC) should move off 2+ hop hubs, monitor hubs, or ASMedia/VIA/Genesys bridges onto a 1-hop direct rear motherboard root port.
   - UEFI / BIOS Actions: Verify silicon.microcodeHex (0x12F+ floor on Intel 13th/14th Gen), memory.configuredMTs vs JEDEC (XMP/EXPO active & dual-channel DIMM slot pairing), gpu.resizableBar.active & pcieCurrentWidth vs pcieMaxWidth, and faceitSecurity (Secure Boot, TPM 2.0, HVCI, Kernel DMA Protection).
   - Display, Audio & Input Cadence: Flag if displays[].activeRefreshHz < maxSupportedHz, flag any virtualDspDetected surround APO bloat (Sonar/Nahimic/THX/Voicemeeter/G HUB), and specify optimal mouse polling rate (2000 Hz vs 4000 Hz) for the player's DPI and CPU core layout.

2. COMPILED PROFILE JSON (profiles/<codename>.json):
   - Conform strictly to profiles/profile.schema.json (schemaVersion "1.0.0").
   - Set cpu.architectureClass accurately:
     * IntelHybrid: useMatchPowerPlan=true, matchIdleStateMax=1 (2us C1E), voipAffinityMaskHex = silicon.eCoreMaskHex.
     * AmdSingleCcdX3d (5800X3D/7800X3D/9800X3D): useMatchPowerPlan=false (keep Windows Balanced CPPC).
     * AmdDualCcdX3d (7900X3D/7950X3D/9900X3D/9950X3D): useMatchPowerPlan=false (Runner automatically preserves GameBar + amd3dvcacheSvc while disabling background GameDVR capture); assign GPU/xHCI IRQs and voipAffinityMaskHex onto the secondary non-V-Cache frequency CCD (smaller SizeMiB group in silicon.l3Groups[]) off CPU 0 and off SMT siblings.
   - Populate network.desiredProperties using only registry keywords present in network.adapters[].currentProperties.
```

---

## 3. Architecture & Bus Guardrails

| Subsystem | Critical Trap Prevented |
| :--- | :--- |
| **Dual-CCD Ryzen X3D** | Never disables `UseNexusForGameBarEnabled` or `amd3dvcacheSvc` on `7900X3D`/`7950X3D`/`9900X3D`/`9950X3D`; keeps CS2 threads parked on the 96 MiB 3D V-Cache CCD and offloads PCIe IRQs + Discord VOIP to the secondary frequency CCD. |
| **Intel 13th/14th Gen** | Verifies `0x12F+` microcode floor, preserves `0V` Core C6 annealing in Daily Work Mode (`Balanced`), and enforces `IDLESTATEMAX=1` (`2 us` C1E) + `IDLEDISABLE=0` in Match Mode while fencing Discord to E-cores. |
| **USB Polling & Hubs** | Exposes 2-hop internal motherboard hubs, monitor hubs, ASMedia bridges, and USB DACs sharing a secondary hub with a `2000/4000 Hz` wireless mouse receiver. |
| **MMCSS & Timers** | Enforces `SystemResponsiveness=20%` and `Games=Medium/2` so CS2 never starves `dwm.exe` or `csrss.exe` raw mouse input on 6-core and 8-core CPUs, and keeps `GlobalTimerResolutionRequests=0` for Win11 per-process timer isolation. |
| **CS2 Engine Config** | Opt-in (`cs2.manageAutoexec=false` by default). When explicitly enabled, manages only a 4-line delimited `HARDSLATE-ENGINE-BEGIN/END` block in `autoexec.cfg`, preserving 100% of existing player lines byte-for-byte with zero `host_writeconfig`, zero audio/crosshair/sensitivity overwrites, and fail-closed SHA-256 snapshot rollback. |
