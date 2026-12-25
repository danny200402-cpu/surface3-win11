# Runs the whole build against fake disk/image commands: no ISO, USB stick or Surface is touched.
$ErrorActionPreference = 'Stop'
$script = Join-Path $PSScriptRoot 'Build-Surface3Usb.ps1'
$tmp = Join-Path ([IO.Path]::GetTempPath()) "s3test-$([guid]::NewGuid())"
$null = New-Item "$tmp/iso/sources", "$tmp/usb", "$tmp/work" -ItemType Directory
'x' | Set-Content "$tmp/iso/sources/install.wim"; 'x' | Set-Content "$tmp/iso/sources/boot.wim"; 'x' | Set-Content "$tmp/win.iso"

function Reset-Fake {
    $global:log = [Collections.Generic.List[string]]::new()
    $global:fake = @{ Tmp = $tmp; Answers = [Collections.Queue]@('3', 'ERASE'); Signed = 'Valid'; Arch = 9; Swap = $false; BadInf = ''; GetDisk = 0 }
}
function Get-PSDrive { [pscustomobject]@{ Free = 100GB } }
function Split-Path { 'C:' }
function Read-Host { $global:fake.Answers.Dequeue() }
function Get-Disk($Number) {
    $global:fake.GetDisk++
    $id = if ($global:fake.Swap -and $global:fake.GetDisk -gt 1) { 'other' } else { 'stick' }
    $all = @(
        [pscustomobject]@{ Number = 0; BusType = 'NVMe'; IsBoot = $true; IsSystem = $true; Size = 500e9; FriendlyName = 'PC'; UniqueId = 'pc'; PartitionStyle = 'GPT' }
        [pscustomobject]@{ Number = 3; BusType = 'USB'; IsBoot = $false; IsSystem = $false; Size = 64e9; FriendlyName = 'Stick'; UniqueId = $id; PartitionStyle = 'MBR' })
    if ($PSBoundParameters.ContainsKey('Number')) { $all | Where-Object Number -EQ $Number } else { $all }
}
function Invoke-WebRequest($Uri, $OutFile, [switch]$UseBasicParsing) { $global:log.Add("download $Uri"); 'msi' | Set-Content $OutFile }
function Get-AuthenticodeSignature { [pscustomobject]@{ Status = $global:fake.Signed; SignerCertificate = @{ Subject = 'CN=Microsoft Corporation, O=Microsoft Corporation' } } }
function Start-Process($FilePath, $ArgumentList, [switch]$Wait, [switch]$PassThru) {
    $out = [regex]::Match($ArgumentList, 'TARGETDIR="(.+)"').Groups[1].Value
    $null = New-Item $out -ItemType Directory
    "[Version]`nClass=HIDClass" | Set-Content "$out/touch.inf" -Encoding Unicode
    "[Version]`nClass = Firmware" | Set-Content "$out/uefi.inf"
    "[Version]`nClass=HIDClass" | Set-Content "$out/CoverFwUpdate.inf"
    "[Version]`nClass=Net" | Set-Content "$out/wifi.inf"
    [pscustomobject]@{ ExitCode = 0 }
}
function Mount-DiskImage([Parameter(Position = 0)]$p, [switch]$PassThru) { 'image' }
function Dismount-DiskImage { $global:log.Add('iso-dismount') }
function Get-Volume { [pscustomobject]@{ DriveLetter = 'ISO' } }
function Join-Path($Path, $ChildPath) { ("$Path/$ChildPath" -replace '^ISO:\\', "$($global:fake.Tmp)/iso" -replace '^U:\\', "$($global:fake.Tmp)/usb" -replace '\\', '/') }
function Get-WindowsImage($ImagePath, $Index) {
    if ($Index) { [pscustomobject]@{ Architecture = $global:fake.Arch; Version = '10.0.26200.1' } }
    else { [pscustomobject]@{ ImageName = 'Windows 11 Home'; ImageIndex = 1 }, [pscustomobject]@{ ImageName = 'Windows 11 Pro'; ImageIndex = 6 } }
}
function robocopy.exe { $global:log.Add("copy $($args[0]) $($args[1])"); $null = New-Item "$($args[1])/sources" -ItemType Directory -Force -ErrorAction SilentlyContinue
    if ($args[0] -like 'ISO*') { 'x' | Set-Content "$($args[1])/sources/boot.wim" }; $global:LASTEXITCODE = 1 }
function Export-WindowsImage($SourceImagePath, $SourceIndex, $DestinationImagePath, $CompressionType) { $global:log.Add("export $SourceIndex"); 'x' | Set-Content $DestinationImagePath }
function Mount-WindowsImage($ImagePath, $Index, $Path) { $global:fake.Now = ($ImagePath -split '[\\/]')[-1]; $global:log.Add("mount $($global:fake.Now) $Index") }
function Dismount-WindowsImage($Path, [switch]$Save, [switch]$Discard) {
    Get-ChildItem $Path -Recurse -Filter *.url | ForEach-Object { $global:log.Add("shortcut $($_.Directory.Name) $((Get-Content $_.FullName)[1])") }
    $global:log.Add("dismount $($global:fake.Now) $(if ($Save) { 'save' } else { 'discard' })") }
function Get-AppxProvisionedPackage($Path) { 'MSTeams', 'Microsoft.WindowsStore', 'Microsoft.SecHealthUI' | ForEach-Object { [pscustomobject]@{ DisplayName = $_; PackageName = "$_-pkg" } } }
function Remove-AppxProvisionedPackage($Path, $PackageName) { $global:log.Add("remove $PackageName") }
function Add-WindowsDriver($Path, $Driver) { $n = ($Driver -split '[\\/]')[-1]; if ($n -match $global:fake.BadInf -and $global:fake.BadInf) { throw 'rejected' }; $global:log.Add("driver $($global:fake.Now) $n") }
function reg.exe { $global:log.Add("reg $args"); $global:LASTEXITCODE = 0 }
function Clear-Disk($Number, [switch]$RemoveData, [switch]$RemoveOEM, [switch]$Confirm) { $global:log.Add("ERASE $Number") }
function Initialize-Disk { }
function New-Partition($DiskNumber, [switch]$AssignDriveLetter, $Size, [switch]$UseMaximumSize) { $global:log.Add("partition $DiskNumber $Size"); [pscustomobject]@{ DriveLetter = 'U' } }
function Format-Volume { }
function Split-WindowsImage($ImagePath, $SplitImagePath, $FileSize, [switch]$CheckIntegrity) { $global:log.Add("split $FileSize") }

$script:bad = 0
function Assert($What, $Ok) { if ($Ok) { "ok   $What" } else { "FAIL $What"; $script:bad++ } }
function Build([hashtable]$Extra = @{}) { try { $null = & $script -Iso "$tmp/win.iso" -Model Verizon -WorkDir "$tmp/work" @Extra 3>$null 6>$null; '' } catch { "$_" } }
function Has($Text) { [bool]($global:log | Where-Object { $_ -like $Text }) }
function Clear-Work { Get-ChildItem "$tmp/work" | Remove-Item -Recurse -Force }

Reset-Fake; $e = Build
Assert "full build succeeds $e" ($e -eq '')
Assert 'downloads the chosen model' (Has 'download *LTE-VZ_*')
Assert 'Windows gets every driver' ((Has 'driver install.wim touch.inf') -and (Has 'driver install.wim uefi.inf') -and (Has 'driver install.wim wifi.inf'))
Assert 'Setup gets touch only, never firmware' ((Has 'driver boot.wim touch.inf') -and -not (Has 'driver boot.wim uefi.inf') -and -not (Has 'driver boot.wim CoverFwUpdate.inf') -and -not (Has 'driver boot.wim wifi.inf'))
Assert 'removes extras, keeps Store and Security' ((Has 'remove MSTeams-pkg') -and @($log -like 'remove *').Count -eq 1)
Assert 'Claude is on the desktop and Start menu' ((Has 'shortcut Desktop URL=https://claude.ai/') -and (Has 'shortcut Programs URL=https://claude.ai/'))
Assert 'Microsoft AI is switched off' ((Has 'reg add *WindowsCopilot /v TurnOffWindowsCopilot * /d 1 /f') -and (Has 'reg add *WindowsAI /v AllowRecallEnablement * /d 0 /f') -and (Has 'reg add *WindowsNotepad /v DisableAIFeatures * /d 1 /f') -and (Has 'reg add *Paint /v DisableCocreator * /d 1 /f') -and (Has 'reg add *Edge /v HubsSidebarEnabled * /d 0 /f'))
Assert 'Setup skips the hardware checks' (@($log -like 'reg add *LabConfig*').Count -eq 5)
Assert 'every loaded hive is unloaded' (@($log -like 'reg load*').Count -eq @($log -like 'reg unload*').Count)
Assert 'both images saved' ((Has 'dismount install.wim save') -and (Has 'dismount boot.wim save'))
Assert 'erases only the chosen stick, after the build' (@($log -like 'ERASE*').Count -eq 1 -and (Has 'ERASE 3') -and $log.IndexOf('ERASE 3') -gt $log.IndexOf('dismount boot.wim save'))
Assert 'splits the image for FAT32' (Has 'split 3800')
Assert 'cleans up' (@(Get-ChildItem "$tmp/work" -Directory).Count -eq 0)

function Assert-Refuses($What, $Match, [hashtable]$Extra = @{}) { $e = Build $Extra; Assert "$What [$e]" ($e -match $Match -and -not (Has 'ERASE*')); Clear-Work }
Clear-Work
Reset-Fake; $fake.Answers = [Collections.Queue]@('3', 'yes'); Assert-Refuses 'needs ERASE typed' 'Cancelled'
Reset-Fake; $fake.Answers = [Collections.Queue]@('0', 'ERASE'); Assert-Refuses 'cannot pick the PC disk' 'not in the list'
Reset-Fake; $fake.Swap = $true; Assert-Refuses 'stops if the stick was swapped' 'changed'
Reset-Fake; $fake.Signed = 'HashMismatch'; Assert-Refuses 'rejects an unsigned pack' 'not signed'
Reset-Fake; $fake.Arch = 12; Assert-Refuses 'rejects an ARM ISO' 'x64'
Reset-Fake; Assert-Refuses 'lists editions' 'Windows 11 Pro' @{ Edition = 'Nope' }
Reset-Fake; $fake.BadInf = '.'; Assert-Refuses 'stops if no driver fits' 'rejected every'
Assert 'failed image is discarded' (Has 'dismount install.wim discard')
Reset-Fake; $fake.BadInf = 'wifi'; $e = Build; Assert "one bad driver does not stop the build $e" ($e -eq '')

Remove-Item $tmp -Recurse -Force
if ($bad) { throw "$bad test(s) failed" }
$global:LASTEXITCODE = 0   # the fake robocopy leaves 1 (its success code), which CI reads as failure
'All tests passed'
