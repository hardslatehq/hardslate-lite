# HARDSLATE // LITE

Single-OS Counter-Strike 2 & FACEIT hardware audit, enforcement, and Match Mode utility built on pure Ring-3 Windows PowerShell 5.1, inline C# P/Invoke, and a dark Carbon Match Deck WPF interface.

- **100% FACEIT AC & VAC Safe:** Pure user-mode Ring-3 Win32/COM APIs. Zero `.sys` kernel drivers, zero process memory handles on `cs2.exe`/`steam.exe`/`FACEIT*`, zero BCD timer hacks, and full Secure Boot + TPM 2.0 + HVCI + Kernel DMA Guard verification.
- **Zero Runtime LLM Tokens:** Hardware physics and topology analysis runs offline at compile-time; the runner executes locally in milliseconds with zero cloud API calls.
- **Multi-Architecture Silicon & GPU Aware:** Supports Intel Hybrid (`12th-14th Gen` / `Core Ultra`), AMD Ryzen Standard, Single-CCD 3D V-Cache (`5800X3D` / `7800X3D` / `9800X3D`), Dual-CCD 3D V-Cache (`7900X3D` / `7950X3D` / `9900X3D` / `9950X3D` with automatic `GameBar` + `amd3dvcacheSvc` CCD-parking protection), NVIDIA (`NVML` + `NVAPI` DRS), and AMD Radeon (`ReBAR/SAM` + `Independent Flip`).

---

## Quick Launch (Windows 11 PowerShell)

```powershell
irm https://raw.githubusercontent.com/hardslatehq/hardslate-lite/main/run.ps1 | iex
```

---

## 3-Step Friend Workflow

1. **Export Read-Only Intake (`~3s`, Zero Changes):** Click **`1. EXPORT INTAKE JSON`** to save `intake-<rig>.json` to your Desktop (anonymized by default) and send it for your offline hardware pass.
2. **Apply Physical Port & BIOS Briefing + Load Profile:** Follow your tailored USB port & BIOS checklist, then click **`2. LOAD PROFILE JSON`** to load your compiled `profiles/<codename>.json` file.
3. **Enforce, Verify Cadence & Arm Match Mode:**
   - Click **`ELEVATE ADMIN`**, preview with **`DRY-RUN (-WHATIF)`**, and click **`3. ENFORCE BASELINE`** (an automatic rollback snapshot is saved under `%LOCALAPPDATA%\HardslateLite\backups\`).
   - Open **`POLL RATE BENCH`** to verify true conservation-of-time `1000 / 2000 / 4000 Hz` USB mouse cadence and jitter (`+/- us`).
   - Toggle **`MATCH ARMED`** (or click **`SHORTCUT`** to place a 1-click `HARDSLATE Match Mode Toggle` shortcut on your Desktop) before queueing CS2 / FACEIT.

---

## Headless CLI Switches

```powershell
# Export read-only hardware intake JSON
.\run.ps1 -ExportIntake -RigTag friend01

# Run 8-branch audit table in console
.\run.ps1 -AuditOnly -ProfilePath .\profiles\examples\synthetic-9800x3d-nvidia.json

# Preview enforcement with zero system mutations (-WhatIfSwitch)
.\run.ps1 -ApplyBaseline -WhatIfSwitch -ProfilePath .\profiles\examples\synthetic-7950x3d-radeon.json

# Toggle Match Mode <-> Daily Work Mode
.\run.ps1 -ToggleMatchMode
```

---

## Repository Layout

| Path | Description |
| :--- | :--- |
| `run.ps1` | Compiled single-file 7-bit-ASCII entry point for `irm ... \| iex` or local execution. |
| `build.ps1` | Concatenates `src/01..05` into `run.ps1`, verifies 7-bit ASCII + PS 5.1 AST syntax, and runs air-gap checks. |
| `src/01-NativeInterop.ps1` | Byte-cached C# 5.0 P/Invoke assembly (`CfgMgr32`, `GetLogicalProcessorInformationEx`, `CoreAudio`, `DisplayConfig`, `PowrProf`, `TBS`/`NtDll`, `NVML`/`NVAPI`, `WM_INPUT`). |
| `src/02-IntakeEngine.ps1` | Read-only hardware, USB hop/sibling, PCIe, display, audio APO, NIC, security, and multi-drive Steam VDF collector. |
| `src/03-AuditAndEnforce.ps1` | 8-branch auditor, idempotent enforcer, rollback snapshot manager, and writable two-tier CS2 `autoexec.cfg` + `hardslate_prefs.cfg` tuner. |
| `src/04-MatchMode.ps1` | Reversible `WORK <-> MATCH` power, display, audio, and Discord VOIP controller + Desktop shortcut installer. |
| `src/05-CarbonWpfUi.ps1` | Dark Carbon Match Deck WPF XAML interface and CLI/GUI entry dispatcher. |
| `profiles/profile.schema.json` | JSON schema + synthetic reference profiles under `profiles/examples/`. |
| `docs/CARBON-BRIEFING-PLAYBOOK.md` | Offline Carbon analysis playbook for generating friend briefings and compiled profiles. |
| `tests/Test-HardslateLite.ps1` | Automated PowerShell 5.1 verification suite. |
