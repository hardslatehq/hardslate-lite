# HARDSLATE

Lightweight Counter-Strike 2 & FACEIT hardware audit, USB/PCIe topology inspector, and reversible Match Mode utility built on pure Ring-3 Windows PowerShell 5.1, inline C# P/Invoke, and a native dark WPF Match Deck interface (`https://hardslate.com`).

- **100% FACEIT AC & VAC Safe:** Pure user-mode Ring-3 Win32 and COM APIs. Zero `.sys` kernel drivers, zero process memory handles on `cs2.exe`, `steam.exe`, or `FACEIT*`, zero BCD timer overrides, and full Secure Boot + TPM 2.0 + HVCI + Kernel DMA Protection verification.
- **Privacy-First Hardware Intake:** Exports anonymized topology profiles (`intake-<rig>.json`) in `~0.3s` with automatic redaction of Windows usernames, hostnames, SteamID64s, NIC MAC EUI-64s, and USB device serial numbers.
- **Multi-Architecture Silicon & GPU Aware:** Supports Intel Hybrid (`12th-14th Gen` / `Core Ultra`, with Raptor Lake-scoped `0x12F` microcode floor), AMD Ryzen Standard (`amdppm` health & C1E Match Plan), Single-CCD 3D V-Cache (`5800X3D` / `7800X3D` / `9800X3D`), Dual-CCD 3D V-Cache (`7900X3D` / `7950X3D` / `9900X3D` / `9950X3D` with automatic `GameBar` + `amd3dvcacheSvc` CCD-parking protection), NVIDIA (`NVML` + `NVAPI` DRS), and AMD Radeon (`ReBAR/SAM` + `Independent Flip`).

---

## Quick Launch (Windows 11 PowerShell)

```powershell
irm https://hardslate.com/hardslate.ps1 | iex
```

---

## 3-Step Player Workflow

1. **Export Read-Only Intake (`~0.3s`, Zero Changes):** Click **`1. EXPORT INTAKE`** to save `intake-<rig>.json` to your Desktop and share it for your tailored hardware pass.
2. **Apply Physical Port & BIOS Checklist + Load Profile:** Follow your USB root-port and BIOS checklist, then click **`2. LOAD PROFILE`** to load your compiled `profiles/<codename>.json` file (or click **`AUTO-SCAN`** to reset back to generic hardware audit mode).
3. **Apply Baseline, Verify Cadence & Arm Match Mode:**
   - Select any row in the Invariant Matrix to inspect full untruncated telemetry (including DRAM dual-channel slot pairing and Steam launch-flag/bind checks) and remediation guidance in the **Selected Check Inspector** bar. Use `F5` to refresh, `Ctrl+F` to filter checks, and `Esc` to clear.
   - Preview with **`PREVIEW (-WHATIF)`**, click **`ELEVATE ADMIN`**, and apply with **`3. APPLY BASELINE`** (reviews every pending diff in a pre-apply modal, verifies an immutable golden original + SHA-256 history snapshot before any change, and writes a plain-English **Change Receipt** under `%LOCALAPPDATA%\HardslateLite\backups\`). CS2 `autoexec.cfg` management is strictly opt-in and never touches sensitivity, crosshair, audio cvars, or `host_writeconfig`.
   - Open **`POLL BENCH`** to measure true conservation-of-time `1000 / 2000 / 4000 / 8000 Hz` USB mouse cadence and jitter (`+/- us`).
   - Switch to **`MATCH MODE`** (or click **`SHORTCUT`** to drop a 1-click `HARDSLATE Match Mode Toggle` shortcut on your Desktop) before queueing CS2 or FACEIT.

---

## Headless CLI Switches

```powershell
# Export anonymized read-only hardware intake JSON
.\hardslate.ps1 -ExportIntake -RigTag rig01

# Run 8-branch audit table in console
.\hardslate.ps1 -AuditOnly -ProfilePath .\profiles\examples\synthetic-9800x3d-nvidia.json

# Preview enforcement with zero system mutations (-WhatIfSwitch)
.\hardslate.ps1 -ApplyBaseline -WhatIfSwitch -ProfilePath .\profiles\examples\synthetic-7950x3d-radeon.json

# Toggle Match Mode <-> Daily Work Mode
.\hardslate.ps1 -ToggleMatchMode
```

---

## Repository Layout

| Path | Description |
| :--- | :--- |
| `hardslate.ps1` | Compiled single-file 7-bit-ASCII entry point for `irm https://hardslate.com/hardslate.ps1 \| iex` or local execution. |
| `build.ps1` | Concatenates `src/01..05` into `hardslate.ps1`, verifies 7-bit ASCII + PS 5.1 AST syntax, and runs air-gap checks. |
| `src/01-NativeInterop.ps1` | Byte-cached C# 5.0 P/Invoke assembly (`CfgMgr32`, `GetLogicalProcessorInformationEx`, `SMBIOS Type 17`, `CoreAudio`, `DisplayConfig`, `PowrProf`, `TBS`/`NtDll`, `NVML`/`NVAPI`, async `WM_INPUT`). |
| `src/02-IntakeEngine.ps1` | Anonymized read-only hardware, USB hop/sibling, PCIe, display, audio APO, NIC, security, and multi-drive Steam VDF collector. |
| `src/03-AuditAndEnforce.ps1` | 8-branch auditor, idempotent enforcer, fail-closed SHA-256 golden+history snapshot gate, Change Receipt ledger, full symmetrical rollback, and opt-in delimited CS2 engine block manager. |
| `src/04-MatchMode.ps1` | Reversible `WORK <-> MATCH` power, display, audio, and Discord VOIP controller guarded by the fail-closed snapshot gate + Desktop shortcut installer. |
| `src/05-MatchDeckUi.ps1` | Dark 3-tab WPF `HARDSLATE` Match Deck (`OVERVIEW`, `DIAGNOSTICS`, `TUNING`) with Pre-Apply Diff Preview, Change Receipt & Rollback modal, Selected Check Inspector, async poll bench, and CLI/GUI dispatcher. |
| `profiles/profile.schema.json` | JSON schema + synthetic reference profiles under `profiles/examples/`. |
| `docs/PROFILE-COMPILATION-GUIDE.md` | Offline profile compilation specification and architecture guardrails. |
| `tests/Test-HardslateLite.ps1` | Automated PowerShell 5.1 verification and debug suite. |
| `tests/Test-SyntheticFixtures.ps1` | 5-rig synthetic fixture schema, bitmask physics, and isolated `-WhatIfSwitch` torture suite. |
