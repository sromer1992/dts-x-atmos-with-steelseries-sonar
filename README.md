# FixAudio: DTS / Dolby Atmos with SteelSeries Sonar

Newer SteelSeries headsets (Arctis Nova Wireless and others) dropped DTS
Headphone:X and Dolby Atmos in favour of SteelSeries Sonar. FixAudio lets you
use **both**: Windows applies DTS or Atmos first, then hands the audio to Sonar,
so you keep ChatMix and your mic settings.

Originally shared as a fix on
[r/steelseries](https://www.reddit.com/r/steelseries/comments/1pc9zci/comment/odbc02h/?context=1).

## How it works

```text
Game / app audio > CABLE Input            (Windows applies DTS / Atmos here)
                 > CABLE Output           ("Listen to this device")
                 > SteelSeries Sonar - Gaming
                 > your headset
Voice chat       > SteelSeries Sonar - Chat > your headset
```

Windows spatial sound needs a stereo output, but Sonar's virtual device is
7.1, so the Spatial sound option is greyed out while Sonar is your default.
Routing through the free VB-Audio Virtual Cable gets around that.

Sonar tends to grab the default device back when it starts. FixAudio installs
a small scheduled task that runs at login, sets CABLE Input as the default
again, and opens your spatial sound app so Windows re-applies DTS or Atmos.

## What you need

- Windows 10 or 11
- **SteelSeries GG** with Sonar
- **VB-Audio Virtual Cable** (free; the dashboard can install it for you)
- **DTS Sound Unbound** or **Dolby Access** from the Microsoft Store
  (free trial, then a one-time purchase)

## Install

1. Download the latest ZIP from
   [Releases](https://github.com/sromer1992/dts-x-atmos-with-steelseries-sonar/releases)
   and extract all of it (or clone this repository). Keep the files together.
2. Double-click **Setup.bat**. The FixAudio dashboard opens.
3. Open **Setup guide** and follow the four steps. Use **Install VB-CABLE** if
   you don't have it yet, then reboot and open Setup.bat again.
4. Back on **Overview**, choose **Install / update** and pick a permanent
   folder (for example `%USERPROFILE%\FixAudio`).
5. Press **Repair now**, then play something and listen.

The dashboard runs as your normal user and asks for administrator permission
only when a step needs it (installing the driver, or updating a task an older
version created with admin rights).

## The one-time manual setup

FixAudio can't change these for you, so the Setup guide walks you through them:

1. **Sound settings:** select *CABLE Input* and set its Spatial sound to
   *DTS Headphone:X* or *Dolby Atmos for Headphones*.
2. **Recording devices:** open *CABLE Output > Properties > Listen*, tick
   *Listen to this device*, and choose *SteelSeries Sonar - Gaming*.
3. **SteelSeries GG > Sonar:** set your headset as the output and turn Sonar's
   own Spatial Audio **off**, so 3D processing isn't applied twice. For
   separate ChatMix, choose *SteelSeries Sonar - Chat* in Discord or your other
   voice app.
4. **Test sound:** you should hear a chime in your headset.

## The dashboard

- **Overview:** your current playback device, voice routing, device checks and
  the last repair. **Repair now**, **Pause automatic**, **Install / update** and
  **Copy report** live here.
- **Audio options:** which spatial app to open (Auto, DTS, Dolby or None),
  whether voice audio goes through CABLE, and optional repair after unlocking
  or waking from sleep.
- **Setup guide:** the steps above, with shortcuts to the right Windows
  settings, SteelSeries GG, the Store and a test chime.
- **History & logs:** recent log entries, backups you can restore, report
  export, and uninstall.

You don't need to keep the dashboard open. The scheduled task does the work
at login; there's no background service or tray app.

## If sound stops working

1. Check **SteelSeries GG > Sonar**: each channel's output should be your
   headset (Sonar sometimes resets this).
2. Re-check the **Listen** tab on CABLE Output (step 2 above).
3. Press **Repair now** in the dashboard, or reboot.
4. Still stuck? Use **Copy report** and include it when you ask for help.
   Your username, computer name and profile paths are removed, and nothing is
   sent anywhere automatically.

FixAudio can confirm the right devices exist and are set as defaults. It
**can't** see the Listen destination, which device Sonar outputs to, or
whether DTS / Atmos is active, so a listening test is always the final check.

## Uninstall

In the dashboard, open **History & logs > Uninstall FixAudio**. This removes
the scheduled task, the installed script and its options file. It leaves
VB-CABLE, your spatial sound app, logs, backups and your current Windows sound
settings alone. Afterwards, pick your headset as the Windows output again and
uninstall VB-CABLE from Installed apps if you no longer need it.

## Advanced

<details>
<summary>Options file</summary>

Your choices are saved beside the installed script in `FixAudio.config.json`:

```json
{
  "SetCommunications": false,
  "SpatialApp": "Auto",
  "RepairOnUnlock": false,
  "RepairOnResume": false
}
```

- `SetCommunications`: `false` leaves voice routing alone (best for ChatMix).
  `true` also makes CABLE the default communications device, which mixes
  voice apps that use that default into Sonar Gaming.
- `SpatialApp`: `DTS`, `Dolby`, `Auto` or `None`. Auto opens the app only when
  exactly one is installed. Opening the app doesn't select the Windows spatial
  format for you. FixAudio closes the app's window afterwards with a normal
  close request and never force-kills it.
- `RepairOnUnlock` / `RepairOnResume`: also repair after unlocking Windows or
  waking from sleep. Automatic runs have a two-minute cooldown. Resume uses
  Windows' Power-Troubleshooter event 1, which some sleep modes don't emit.

</details>

<details>
<summary>What gets installed, updates and backups</summary>

- `FixAudio.ps1` and `FixAudio.config.json` in the folder you choose.
- A scheduled task named **FixAudio** that runs as you, without admin rights,
  at login (plus unlock / resume if enabled), with a six-minute time limit.
- The **AudioDeviceCmdlets 3.1.0.2** PowerShell module for your user. Login
  never downloads anything.
- A log at `%USERPROFILE%\FixAudio.log` and the last result at
  `%LOCALAPPDATA%\FixAudio\last-run.json`.

The VB-CABLE download is checked against a pinned SHA256 and the publisher's
signature before it runs. If VB-Audio changes the file, FixAudio refuses it;
use the [VB-Audio website](https://vb-audio.com/Cable/) instead.

Updates keep your options and paused state, verify the installed files and
task, and roll back if anything fails. Each update first saves a backup in a
`.FixAudio-backup-*` folder beside the script; the newest three are kept and
can be restored from **History & logs**.

Headless update, run as the task's owner:

```powershell
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File .\Setup.ps1 -UpdateInstalled
```

Read-only check of the installed copy (changes nothing, opens no apps):

```powershell
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "C:\path\to\FixAudio.ps1" -CheckOnly
```

Exit code 0 means the device and default checks passed; 1 means one failed.

</details>

## Development

| File | Purpose |
| --- | --- |
| `Setup.bat` | Double-click entry point; opens the dashboard |
| `Setup.ps1` | Dashboard entry point and background worker |
| `FixAudio.ps1` | The login script that gets installed (holds the version number) |
| `FixAudio.Core.ps1` | Install, update and task helpers |
| `FixAudio.Management.ps1` | Backups, restore, uninstall, status and driver download |
| `FixAudio.UI.ps1` | The WinForms dashboard |
| `FixAudio.config.json` | Default options for new installs |
| `Build-Release.ps1` | Builds `dist/FixAudio-<version>.zip` with checksums |
| `tests/` | Regression and dashboard worker tests (Windows PowerShell 5.1) |

```powershell
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File .\tests\Regression.Tests.ps1
powershell.exe -NoProfile -NonInteractive -STA -ExecutionPolicy Bypass -File .\tests\UI.Worker.Tests.ps1
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File .\Build-Release.ps1
```

The tests mock audio and Task Scheduler calls, so they change nothing on your
PC. CI runs them on Windows for every pull request and push to `master`.
To publish a release, bump `$ScriptVersion` in `FixAudio.ps1`, add a
`CHANGELOG.md` entry, and push a tag such as `v1.2.2`; CI attaches the
tested ZIP to a new GitHub release.

## License

[MIT](LICENSE)
