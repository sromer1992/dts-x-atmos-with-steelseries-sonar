# Changelog

## Unreleased

- Redesign the dashboard in the Windows 11 Settings style: a left navigation rail, a status panel with
  Repair now, settings tiles for every option, numbered setup steps, and a Remove section for uninstalling.
  Every existing action and check is kept.

## 1.2.2 - 2026-12-14

- Wait for a unique CABLE Input, CABLE Output and Sonar Gaming endpoint before switching defaults.
  Recheck device IDs during recovery and final verification so reconnects and duplicate devices are handled correctly.
- Retry temporary device and log failures. Only a successful automatic run starts the two-minute cooldown.
  Optional resume recovery also listens for Kernel-Power event 507.
- Recheck the spatial app after a delayed repair. Preserve open windows, and restrict close retries to the
  window detected after launch.
- Prevent simultaneous setup and repair operations. Verify task triggers after installation, reject unexpected
  destinations and task actions, and prevent an older package from silently downgrading the installed runtime.
- Reuse a correctly configured login task during updates. This avoids requesting administrator access to
  rewrite an unchanged task. Task changes still require write access.
- Preserve incomplete backups and count only validated restore points toward the three-backup limit.
  Rollback restores only files that setup changed.
- Show actual voice routing, distinguish unreadable tasks from missing installations, and keep the dashboard
  open while changes are in progress. Preserve completion messages and unsaved edits during refresh.
- Expand Windows PowerShell regression, dashboard, and release package checks.

## 1.2.1 - 2026-11-17

- Close the spatial app's window after launching it. DTS Sound Unbound and Dolby Access are UWP apps whose
  window belongs to ApplicationFrameHost, so FixAudio now waits up to 20 seconds for an `ApplicationFrameWindow`
  with the exact app title and sends it a normal close request. It never force-closes the app.
- Check that the scheduled task can be replaced before an update, options save, restore, or uninstall changes
  any file or backup. Without administrator rights these now stop with nothing changed, and the dashboard
  retries elevated. Previously this failed after a rollback, with a misleading warning and an extra backup.

## 1.2.0 - 2026-10-17

- Add a native dashboard with Overview, Audio options, Setup guide, and History/logs.
- Add manual repair, pause/resume, redacted diagnostic reports, backup restore, and scoped uninstall.
- Add opt-in unlock and resume recovery, a two-minute automatic cooldown, and a per-user repair mutex.
- Wait for audio endpoints and launch the spatial app after a successful delayed recovery.
- Run long operations in background workers; elevate only when needed and reject a changed Windows identity.
- Verify the VB-CABLE archive checksum and installer publisher before execution.
- Keep three backups, with checksums on new backups; preserve paused task state during updates.
- Add Windows CI and a versioned ZIP builder with file and archive checksums.

## 1.1.0 - 2026-10-17

- Monitor both requested defaults and verify endpoint IDs.
- Require the bridge and Sonar endpoints while disclosing unverified routing/spatial settings.
- Move dependency installation into setup and preserve user options during verified updates.
- Add staged deployment, rollback, least-privilege task execution, and regression checks.
