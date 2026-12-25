## v2.14.0-dev (2026-12-24 night, local only, Dell test pending)
- Single-instance guard: named mutex `Local\SmartLifeTeck.SltSmartInstall` held for process lifetime; second launch shows friendly "already open" notice and exits, so two copies cannot run install/uninstall batches at once. Finding from 2026-12-24 v2.13 Dell proof: test ran twice and left two windows open (screenshots 11/14), no guard existed.
- Fail-open if mutex creation itself fails (app still opens, crash guard unchanged). tests/verify_v214.py added.
- NOT Dell-tested yet, NOT released: Dell test next morning window (launch twice, second must show notice only), screenshot+recording for Shahzad, approval before GitHub/website/Store/customers.

## v2.13.0-dev (2026-12-24, local only)
- Shahzad feedback: top buttons SLT Essential / Install Selected / Uninstall (Multiple) / Import Plan REMOVED. Remaining 6 (Update Selected, Tools Hub 400+, Tools Hub App, Rescan Installed, Clear Selection, Check Update) in ONE wider row; selection badge moved to hero bar.
- Dual-purpose mode buttons: first click activates Install/Uninstall Mode; tick apps and click the SAME active mode button again to start. Button text shows "INSTALL MODE - Click to Install (3)" / "UNINSTALL MODE - Click to Uninstall (3)" with hint text. No selection = never starts empty batch. Switching mode clears selection (existing logic).
- Install/Uninstall popup follows selected theme (dark/light/system) with colourful action accent (green install / blue update / red uninstall), 2-column compact status cards, Overall bar, Cancel Batch, friendly errors only (no raw XAML/technical text).
- Completion: Congratulations popup + system sound + Windows notification (tray balloon, no extra dependency). "Successfully Installed/Uninstalled - Thank you for choosing Smart Life Teck - Developed by Shahzad Khan" with honest OK/Failed/Skipped counts.
- UAC honesty: Windows UAC runs on the secure desktop - no app can move it or press Yes, and secure desktop is never disabled. Mitigation: clear pre-batch notice with 3-2-1 countdown ("Windows permission popup will appear - please press Yes"), status popup stays topmost + taskbar flash, reminder text during batch. Each app installer may still ask separately; grouping into one Yes would need running everything as administrator, which breaks user-scope apps, so it is not forced.
- Startup splash card: logo, "100+ Best Software - 400+ Web Tools - Multi Install & Uninstall in One Click - Smart Life Teck", fuel/progress bar tied to REAL scan stages (hardware model/CPU/RAM/disk via CIM + installed-software detection), scan step text, click to skip waiting. Hardware summary shown in left sidebar after scan.
- Dell proof 2026-12-24: EarTrumpet+Espanso+Syncthing installed via INSTALL MODE - Click to Install (3), then uninstalled via UNINSTALL MODE - Click to Uninstall (3), Congratulations+toast both times, winget confirms absent. Splash/main/popup/small-width screenshots + 4:57 recording in goals hidden_files test-2026-12-24-v213/results. App left open maximised, one folder+zip on Desktop.
- tests/verify_v213.py 37/37. Dev only - nothing to GitHub/website/Store/customers.

# v2.11.0-dev (2026-12-24, local only)
- Shahzad feedback: left sidebar like SLT Smart PC Boost (Install Mode / Uninstall Mode + vertical categories with counts + Quick Packs + Rescan/Clear), top action tabs stay.
- Responsive cards stretch to full window width on resize - no empty right column.
- Uninstall Mode: installed apps first and tickable (red selection), not-installed dimmed/locked; Install button disabled in Uninstall Mode and vice versa; mode shown in selection badge + hint.
- Default theme = System Theme (follows Windows light/dark); other themes still selectable.
- Footer wraps, Installed pill no longer cuts, header subtitle no longer slides under search.

# v2.10.0-dev (2026-12-24, local only)
- Shahzad feedback: right marketing banner removed, app grid full window.
- Install status compact 2-column cards, 8-10 apps one window + overall.
- Auto-rescan after batch, successful apps untick, Installed badges refresh; Rescan Installed + Clear Selection buttons.
- Congratulations presentation on success. Friendly not-verified message.

# v2.9.0-dev (2026-12-24, local only)
- Catalog SHA-256 integrity fail-closed for both catalogs.
- Cancel Batch during install/update/uninstall: current winget process stops, remaining apps Skipped (Cancelled), never Verified.
- Per-monitor DPI awareness before WPF (maximised overflow fix).
- Honest final summary counts OK/Failed/Skipped.
- 2026-12-24 16:50 cycle: source secured on VM (was Dell-only); "right side cut" proved a non-DPI-aware capture crop (3840x2400 @250%), full-window DPI-aware screenshot clean. Polish: header subtitle ellipsis, hero badge no-stretch, footer city text fits. tests/verify_v29.py 12/12.

# v2.8.0-dev
- Design 1+3: SLT Emerald Glass default + Fluent/macOS/Dracula/Nord/Catppuccin/OneDark/Discord/Spotify/System themes.
- All action buttons moved to beautiful TOP toolbar (Install/Update/Uninstall Multiple/Essential/Tools Hub/Tools Hub App/Import/Check Update + selected size badge). Footer = branding/social only.
- Smaller cards 208px (was 276), Tools Hub cards 236px - more per row like Tools Hub plugin.
- FIX status popup: v2.7 DialogResult closed popup then re-Show failed, so no status window seen. v2.8 one modeless Topmost popup stays open review->Start->overall+per-app %->Done Close.
- Dev only, no customer/GitHub/Store release until Shahzad check.

## v2.12.0-dev (2026-12-24)
- Fixed crash: install/uninstall popup XAML had an extra closing StackPanel tag; clicking Uninstall (Multiple) closed the app. Popup now opens correctly.
- Crash guard: unexpected errors are logged to crash.log, friendly message shown, app stays open. No raw technical error shown to user.
- Fast selection: ticking no longer rebuilds all 118 cards; only the ticked card updates (measured 3-82ms on Dell). Icon cache + search debounce.
- Checkbox registers on Checked/Unchecked (mouse, keyboard, accessibility), not only mouse click.
- Design: colourful 3D category buttons (no emoji), big INSTALL/UNINSTALL MODE (Active) buttons, red uninstall hero, two clean top button rows on dark toolbar, nothing cut.
- Batch guard: main window locked during review popup, no double batch, mode/category/tick locked while running.
- WinGet already-installed code treated as Verified; catalog-not-found code explained in plain words; download progress (IO) counts as progress so slow downloads are not killed as stalled.
- Dell proof: EarTrumpet + Espanso + Syncthing installed together (3/3 Verified), then uninstalled together in Uninstall Mode (3/3 Uninstalled, winget confirms absent). Screenshots in goals hidden_files test-2026-12-24-v212/results.
