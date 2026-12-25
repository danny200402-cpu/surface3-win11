# surface3-win11

Builds **one USB stick** that installs Windows 11 on a **Microsoft Surface 3 (4G LTE)**, with Microsoft's Surface 3 drivers already inside.

> **Status: not yet tested on a real Surface 3.** The build logic is tested with simulated disks and images. If you try it, please open an issue with your results.

## What you need

- A Windows 10 or 11 PC with 30 GB free
- A USB stick of 16 GB or more (**it will be erased**)
- The Windows 11 **x64** ISO from [Microsoft](https://www.microsoft.com/software-download/windows11)
- To know your model:

| Type this | Surface 3 LTE version |
|---|---|
| `ATT` | AT&T |
| `Verizon` | Verizon |
| `NorthAmerica` | North America, carrier unlocked |
| `International` | Outside North America, and Y!mobile in Japan |

This is not for the Surface **Pro** 3, Surface Laptop 3 or the Wi-Fi-only Surface 3.

## Make the USB

1. Download this repository as a ZIP and extract it.
2. Double-click `Start.cmd`.
3. Give it the ISO path and your model, pick the USB disk, and type `ERASE`.

It makes Windows 11 Home. For another edition, run this in an administrator PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File .\Build-Surface3Usb.ps1 -Iso C:\path\Win11.iso -Model ATT -Edition "Windows 11 Pro"
```

## Install

**This wipes the tablet.** First back up your files and BitLocker key, and make a [Surface recovery USB](https://support.microsoft.com/surface-recovery-image) so you can go back.

1. Plug the Surface into power. The driver pack includes firmware, which may install on the first restart. Do not let it lose power.
2. Shut down and insert the USB. Hold **Volume Down**, press **Power**, and release Volume Down when the logo appears.
3. Delete the old partitions on the internal drive, select the empty space, and continue.
4. Run Windows Update when it finishes.

If the USB will not start, turn off Secure Boot in the Surface's UEFI (hold **Volume Up**, press **Power**), then turn it back on after installing.

## What it changes

- **Adds:** every driver in Microsoft's pack for your model. Setup itself gets the touch, keyboard and storage ones.
- **Replaces AI with Claude:** puts a Claude shortcut on the desktop and Start menu, and switches off Copilot, Recall, Click to Do, and the AI features in Edge, Notepad and Paint. It opens claude.ai in the browser, because the Claude Windows app needs 8 GB of RAM. Edge will say it is "managed by your organization"; that is these settings.
- **Removes:** Clipchamp, News, Bing Search, Weather, Copilot, Xbox app, Get Help, Office hub, Solitaire, new Outlook, Power Automate, To Do, Dev Home, Feedback Hub, Phone Link, Quick Assist, Widgets, Cross Device, Teams and the OneDrive auto-installer. All can be reinstalled.
- **Turns off:** transparency effects and suggested apps.
- **Skips:** the Windows 11 TPM, Secure Boot, RAM, CPU and storage checks.
- **Keeps:** Microsoft Store, Edge, Defender and Windows Update.

## Limits

- Microsoft made these drivers for Windows 10 and no longer updates them. Some may not work on Windows 11.
- Windows 11 does not support this tablet, so updates are not guaranteed.
- The Atom chip and 2 or 4 GB of RAM are still the limit. Expect light browsing and video.
- Microsoft adds and renames AI features often, so a Windows or Edge update may bring new ones.
- Claude needs an internet connection and your own account. This project is not affiliated with Anthropic or Microsoft.
- You need your own Windows license. No Microsoft files are stored in this repository.

## Test

`test.ps1` runs the build against simulated disks and images. GitHub also runs it on Windows and checks all four real driver packs.
