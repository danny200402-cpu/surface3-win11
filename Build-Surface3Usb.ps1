#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
Builds one Windows 11 install USB for the Surface 3 LTE, with Microsoft's drivers already inside it.
.EXAMPLE
.\Build-Surface3Usb.ps1 -Iso C:\Users\me\Downloads\Win11.iso -Model ATT
#>
param(
    [Parameter(Mandatory, HelpMessage = 'Full path of the Windows 11 x64 ISO')][string]$Iso,
    [Parameter(Mandatory, HelpMessage = 'ATT, Verizon, NorthAmerica or International')]
    [ValidateSet('ATT', 'Verizon', 'NorthAmerica', 'International')][string]$Model,
    [string]$Edition = 'Windows 11 Home',
    [string]$WorkDir = "$env:SystemDrive\Surface3Build"
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # the progress bar makes 5.1 downloads crawl

# Microsoft's final Surface 3 LTE packs (Windows 10, build 18362).
$DriverPacks = @{
    ATT           = 'https://download.microsoft.com/download/9/7/2/9728fcd1-a108-4ee6-adfd-fb33c2320ccf/Surface3_4GLTE-ATT_Win10_18362_1902003_0.msi'
    Verizon       = 'https://download.microsoft.com/download/0/e/b/0eb6a7d2-dde0-4b85-97de-d4330371634c/Surface3_4GLTE-VZ_Win10_18362_1902003_0.msi'
    NorthAmerica  = 'https://download.microsoft.com/download/7/5/7/757b0c6e-0c22-400b-90ea-d8afbd64cc16/Surface3_4GLTE-NorthAmericaUnlocked_Win10_18362_1902003_0.msi'
    International = 'https://download.microsoft.com/download/d/b/9/db9ac338-1f7a-4cfe-97e1-b089ded46831/Surface3_4GLTE-RestOfTheWorld_Win10_18362_1902003_0.msi'
}

# Everything here can be reinstalled from the Microsoft Store.
$RemoveApps = @(
    'Clipchamp.Clipchamp', 'Microsoft.BingNews', 'Microsoft.BingSearch', 'Microsoft.BingWeather',
    'Microsoft.Copilot', 'Microsoft.GamingApp', 'Microsoft.GetHelp', 'Microsoft.MicrosoftOfficeHub',
    'Microsoft.MicrosoftSolitaireCollection', 'Microsoft.OutlookForWindows', 'Microsoft.PowerAutomateDesktop',
    'Microsoft.Todos', 'Microsoft.Windows.DevHome', 'Microsoft.WindowsFeedbackHub', 'Microsoft.YourPhone',
    'MicrosoftCorporationII.QuickAssist', 'MicrosoftWindows.Client.WebExperience', 'MicrosoftWindows.CrossDevice', 'MSTeams'
)

# Switches off Microsoft's AI features. Keys are inside the image's HKLM\SOFTWARE.
$AiOff = @{
    'Policies\Microsoft\Windows\WindowsCopilot'         = @{ TurnOffWindowsCopilot = 1 }
    'Policies\Microsoft\Windows\WindowsAI'              = @{ AllowRecallEnablement = 0; DisableAIDataAnalysis = 1; DisableClickToDo = 1 }
    'Policies\WindowsNotepad'                            = @{ DisableAIFeatures = 1 }
    'Microsoft\Windows\CurrentVersion\Policies\Paint'   = @{ DisableCocreator = 1; DisableGenerativeFill = 1; DisableImageCreator = 1 }
    'Policies\Microsoft\Edge'                           = @{
        HubsSidebarEnabled = 0; Microsoft365CopilotChatIconEnabled = 0; NewTabPageBingChatEnabled = 0
        ComposeInlineEnabled = 0; GenAILocalFoundationalModelSettings = 1   # 1 = do not download a local model
    }
}

# Windows Setup runs from RAM, so it gets only what touch, keyboard and storage need.
$SetupDriverClasses = 'System', 'HIDClass', 'Keyboard', 'Mouse', 'USB', 'SDHost', 'HDC', 'SCSIAdapter'

function Get-SurfaceDriver([string]$Url, [string]$CacheDir, [string]$OutDir) {
    $msi = Join-Path $CacheDir ($Url -split '/')[-1]
    if (-not (Test-Path $msi)) {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest $Url -OutFile $msi -UseBasicParsing
    }
    $signature = Get-AuthenticodeSignature $msi
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') {
        Remove-Item $msi
        throw "The driver pack is damaged or not signed by Microsoft, so it was deleted. Run this again to re-download it."
    }
    # /a only unpacks the files; nothing is installed on this PC.
    $process = Start-Process msiexec.exe -ArgumentList "/a `"$msi`" /qn TARGETDIR=`"$OutDir`"" -Wait -PassThru
    if ($process.ExitCode -ne 0) { throw "Unpacking the driver pack failed (msiexec code $($process.ExitCode))." }
    $inf = @(Get-ChildItem $OutDir -Recurse -Filter *.inf)
    if (-not $inf) { throw 'The driver pack contained no drivers.' }
    $inf
}

function Get-InfClass($Inf) {
    if ((Get-Content $Inf.FullName -Raw) -match '(?mi)^\s*Class\s*=\s*"?(\w+)') { $Matches[1] }
}

function Select-SetupDriver($Drivers) {
    # Some firmware flashers claim an ordinary class; they must not run halfway through Setup.
    $Drivers | Where-Object { $_.Name -notmatch 'FwUpdate|FlashUSB' -and (Get-InfClass $_) -in $SetupDriverClasses }
}

function Add-DriverSet([string]$Mount, $Drivers) {
    $failed = @()
    foreach ($inf in $Drivers) {
        try { $null = Add-WindowsDriver -Path $Mount -Driver $inf.FullName }
        catch { $failed += $inf.Name; Write-Warning "Not added: $($inf.Name): $_" }
    }
    if ($failed.Count -eq @($Drivers).Count) { throw 'Windows rejected every driver.' }
    Write-Host "  Added $(@($Drivers).Count - $failed.Count) of $(@($Drivers).Count) drivers."
}

function Invoke-Reg {
    $null = reg.exe @args
    if ($LASTEXITCODE -ne 0) { throw "reg.exe $args failed." }
}

function Edit-Hive([string]$File, [scriptblock]$Edit) {
    Invoke-Reg load 'HKLM\Surface3' $File
    try { & $Edit } finally { Invoke-Reg unload 'HKLM\Surface3' }
}

function Set-Dword([string]$Key, [string]$Name, [int]$Value) {
    Invoke-Reg add "HKLM\Surface3\$Key" /v $Name /t REG_DWORD /d $Value /f
}

function Edit-Image([string]$Wim, [int]$Index, [string]$Mount, [scriptblock]$Edit) {
    Set-ItemProperty $Wim IsReadOnly $false
    $null = New-Item $Mount -ItemType Directory -Force
    $null = Mount-WindowsImage -ImagePath $Wim -Index $Index -Path $Mount
    try { & $Edit; $null = Dismount-WindowsImage -Path $Mount -Save }
    catch { $null = Dismount-WindowsImage -Path $Mount -Discard; throw }
}

function Select-UsbDisk {
    $disks = @(Get-Disk | Where-Object { $_.BusType -eq 'USB' -and -not $_.IsBoot -and -not $_.IsSystem -and $_.Size -ge 15e9 })
    if (-not $disks) { throw 'Plug in a USB stick of 16 GB or more, then run this again.' }
    $disks | ForEach-Object { Write-Host ('  Disk {0}: {1}, {2:N0} GB' -f $_.Number, $_.FriendlyName, ($_.Size / 1e9)) }
    $number = Read-Host 'Number of the USB disk to use'
    $disk = $disks | Where-Object { "$($_.Number)" -eq $number }
    if (-not $disk) { throw "Disk $number is not in the list." }
    if ((Read-Host "EVERYTHING on disk $number ($($disk.FriendlyName)) will be deleted. Type ERASE to agree") -cne 'ERASE') { throw 'Cancelled. Nothing was changed.' }
    $disk
}

function Write-Usb($Disk, [string]$Media, [string]$Wim) {
    # The build takes a while: make sure this number is still the stick the user agreed to erase.
    $now = Get-Disk -Number $Disk.Number
    if ($now.UniqueId -ne $Disk.UniqueId -or $now.BusType -ne 'USB' -or $now.Size -ne $Disk.Size) { throw 'The USB stick changed during the build, so nothing was erased.' }
    if ($now.PartitionStyle -ne 'RAW') { Clear-Disk -Number $Disk.Number -RemoveData -RemoveOEM -Confirm:$false }
    if ((Get-Disk -Number $Disk.Number).PartitionStyle -eq 'RAW') { Initialize-Disk -Number $Disk.Number -PartitionStyle MBR }
    # The Surface boots from FAT32, which Windows only formats up to 32 GB.
    $size = if ($Disk.Size -gt 31GB) { @{ Size = 30GB } } else { @{ UseMaximumSize = $true } }
    $partition = New-Partition -DiskNumber $Disk.Number -AssignDriveLetter @size
    $null = $partition | Format-Volume -FileSystem FAT32 -NewFileSystemLabel SURFACE3
    $root = "$($partition.DriveLetter):\"
    Copy-Media $Media $root
    # FAT32 cannot hold a file over 4 GB, so the image is split; Setup reads .swm parts natively.
    $null = Split-WindowsImage -ImagePath $Wim -SplitImagePath (Join-Path $root 'sources\install.swm') -FileSize 3800 -CheckIntegrity
    $root
}

function Copy-Media([string]$From, [string]$To) {
    $null = robocopy.exe $From $To /E /R:2 /W:2 /A-:R /XF install.wim install.esd /XD 'System Volume Information'
    if ($LASTEXITCODE -ge 8) { throw "Copying Windows files failed (robocopy code $LASTEXITCODE)." }
}

if ($MyInvocation.InvocationName -eq '.') { return }   # dot-sourced by the tests

$Iso = (Resolve-Path $Iso.Trim('"')).Path
$null = New-Item $WorkDir -ItemType Directory -Force
if ((Get-PSDrive (Split-Path $WorkDir -Qualifier).TrimEnd(':')).Free -lt 30GB) { throw "Free up 30 GB on the drive that holds $WorkDir first." }
$disk = Select-UsbDisk
$job = Join-Path $WorkDir ([guid]::NewGuid().ToString('N').Substring(0, 8))
$media = Join-Path $job 'media'
$mount = Join-Path $job 'mount'
$wim = Join-Path $job 'install.wim'
$null = New-Item $media -ItemType Directory -Force

try {
    Write-Host '1/5 Getting the Surface 3 drivers from Microsoft...'
    $drivers = Get-SurfaceDriver $DriverPacks[$Model] $WorkDir (Join-Path $job 'drivers')
    $setupDrivers = @(Select-SetupDriver $drivers)
    if (-not $setupDrivers) { throw 'The driver pack has no touch or system drivers.' }

    Write-Host '2/5 Reading the Windows 11 ISO...'
    $isoRoot = "$((Mount-DiskImage $Iso -PassThru | Get-Volume).DriveLetter):\"
    $source = 'install.wim', 'install.esd' | ForEach-Object { Join-Path $isoRoot "sources\$_" } | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $source) { throw 'This is not a Windows install ISO.' }
    $images = Get-WindowsImage -ImagePath $source
    $image = $images | Where-Object ImageName -EQ $Edition
    if (-not $image) { throw "'$Edition' is not in this ISO. Use -Edition with one of: $($images.ImageName -join ', ')" }
    $info = Get-WindowsImage -ImagePath $source -Index $image.ImageIndex
    if ($info.Architecture -ne 9 -or ([version]$info.Version).Build -lt 22000) { throw 'This is not a 64-bit (x64) Windows 11 ISO.' }
    Copy-Media $isoRoot $media
    $null = Export-WindowsImage -SourceImagePath $source -SourceIndex $image.ImageIndex -DestinationImagePath $wim -CompressionType max

    Write-Host '3/5 Removing extras and adding drivers to Windows (this is the slow part)...'
    Edit-Image $wim 1 $mount {
        Get-AppxProvisionedPackage -Path $mount | Where-Object DisplayName -In $RemoveApps | ForEach-Object {
            $null = Remove-AppxProvisionedPackage -Path $mount -PackageName $_.PackageName
        }
        Add-DriverSet $mount $drivers
        # A web shortcut, because Claude's Windows app needs 8 GB of RAM and this tablet has 2 or 4.
        'Users\Public\Desktop', 'ProgramData\Microsoft\Windows\Start Menu\Programs' | ForEach-Object {
            $null = New-Item (Join-Path $mount "$_\Claude.url") -Force -Value "[InternetShortcut]`r`nURL=https://claude.ai/`r`n"
        }
        Edit-Hive (Join-Path $mount 'Windows\System32\config\SOFTWARE') {
            Set-Dword 'Policies\Microsoft\Dsh' AllowNewsAndInterests 0
            Set-Dword 'Policies\Microsoft\Windows\CloudContent' DisableWindowsConsumerFeatures 1
            foreach ($key in $AiOff.Keys) { foreach ($name in $AiOff[$key].Keys) { Set-Dword $key $name $AiOff[$key][$name] } }
            # Lets first-time setup finish offline if the old Wi-Fi driver misbehaves.
            Set-Dword 'Microsoft\Windows\CurrentVersion\OOBE' BypassNRO 1
        }
        Edit-Hive (Join-Path $mount 'Users\Default\NTUSER.DAT') {
            Set-Dword 'Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' EnableTransparency 0
            $run = 'HKLM\Surface3\Software\Microsoft\Windows\CurrentVersion\Run'
            $null = reg.exe query $run
            if ($LASTEXITCODE -eq 0) { Invoke-Reg delete $run /va /f }   # OneDrive's auto-installer
        }
    }

    Write-Host '4/5 Preparing Windows Setup for the Surface 3...'
    Edit-Image (Join-Path $media 'sources\boot.wim') 2 $mount {
        Add-DriverSet $mount $setupDrivers
        Edit-Hive (Join-Path $mount 'Windows\System32\config\SYSTEM') {
            'BypassTPMCheck', 'BypassSecureBootCheck', 'BypassRAMCheck', 'BypassCPUCheck', 'BypassStorageCheck' |
                ForEach-Object { Set-Dword 'Setup\LabConfig' $_ 1 }
        }
    }

    Write-Host '5/5 Writing the USB stick...'
    $root = Write-Usb $disk $media $wim
    Write-Host "Done. $root is ready: eject it and follow 'Install' in the README."
}
finally {
    $null = Dismount-DiskImage $Iso -ErrorAction SilentlyContinue
    Remove-Item $job -Recurse -Force -ErrorAction SilentlyContinue
}
