<#
.SYNOPSIS
    Read-only verification of the Xiaomi Book S (a51) UEFI boot media.

.DESCRIPTION
    Checks a USB disk written from a51-usb.img:
      * partition style is GPT (not MBR)
      * there is a FAT32 volume labelled A51ESP (works even when Windows
        assigns no drive letter to an EF00 partition, using Win32_Volume)
      * /EFI/BOOT/BOOTAA64.EFI, /EFI/BOOT/grub.cfg and /A51 payloads exist
        (including both normal and -nogpu DTBs)
      * SHA-256 hashes match artifacts/images/MANIFEST.txt when present

    This script never writes anything: no partition creation, no formatting,
    no drive-letter assignment, no file changes.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\windows\Verify-A51Usb.ps1
#>
[CmdletBinding()]
param(
    [string]$ManifestPath = ''
)

$ErrorActionPreference = 'Stop'

if (-not $ManifestPath) {
    $ProjectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $ManifestPath = Join-Path $ProjectRoot 'artifacts\images\MANIFEST.txt'
}

function Write-Ok([string]$Text)   { Write-Output ("OK   : " + $Text) }
function Write-Bad([string]$Text)  { Write-Warning ("FAIL : " + $Text); $script:Failures++ }
$script:Failures = 0

$ManifestHashes = @{}
if (Test-Path -LiteralPath $ManifestPath -PathType Leaf) {
    foreach ($Line in Get-Content -LiteralPath $ManifestPath) {
        if ($Line -match '^([^=]+)=(.+)$') {
            $ManifestHashes[$Matches[1].Trim()] = $Matches[2].Trim().ToLowerInvariant()
        }
    }
    Write-Ok ("loaded manifest: {0}" -f $ManifestPath)
}

try {
    $UsbDisks = @(Get-Disk | Where-Object { $_.BusType -eq 'USB' })
} catch {
    Write-Warning 'Cannot query disks. Run this script from an elevated PowerShell (Run as administrator).'
    exit 2
}

if ($UsbDisks.Count -eq 0) {
    Write-Warning 'No USB disk detected. Plug in the written stick and run again.'
    exit 2
}

$A51Vol = Get-CimInstance Win32_Volume | Where-Object { $_.Label -eq 'A51ESP' } | Select-Object -First 1

foreach ($Disk in $UsbDisks) {
    Write-Output ('=== USB disk {0}: {1} ({2:N0} bytes) ===' -f $Disk.Number, $Disk.FriendlyName, $Disk.Size)

    if ($Disk.PartitionStyle -ne 'GPT') {
        Write-Bad ("partition style is '{0}', expected GPT. Rewrite the image in Rufus DD mode." -f $Disk.PartitionStyle)
        continue
    }
    Write-Ok 'partition style GPT'

    $Partitions = @()
    try {
        $Partitions = @(Get-Partition -DiskNumber $Disk.Number -ErrorAction Stop)
    } catch {
        Write-Bad 'cannot enumerate partitions (elevated shell required)'
        continue
    }
    Write-Ok ("partition count {0}" -f $Partitions.Count)

    $Root = $null
    if ($A51Vol -and $A51Vol.DriveLetter) {
        $Root = $A51Vol.DriveLetter + '\'
    } elseif ($A51Vol -and $A51Vol.DeviceID) {
        $Root = $A51Vol.DeviceID
    }
    if (-not $Root) {
        Write-Bad 'no FAT32 volume labelled A51ESP found'
        continue
    }

    Write-Ok ("volume {0} ({1}, label '{2}')" -f $Root, $A51Vol.FileSystem, $A51Vol.Label)
    if ($A51Vol.FileSystem -ne 'FAT32') { Write-Bad 'volume is not FAT32' }

    $RequiredFiles = @(
        @{ Rel = 'EFI\BOOT\BOOTAA64.EFI';              Key = 'bootaa64' },
        @{ Rel = 'A51\Image';                          Key = 'kernel' },
        @{ Rel = 'A51\initramfs.cpio.gz';              Key = 'initramfs' },
        @{ Rel = 'A51\sc8180x-xiaomi-book-12.4.dtb';   Key = 'dtb' },
        @{ Rel = 'A51\sc8180x-xiaomi-book-12.4-nogpu.dtb'; Key = $null },
        @{ Rel = 'A51-IMAGE.txt';                      Key = $null }
    )

    foreach ($Item in $RequiredFiles) {
        $Path = Join-Path $Root $Item.Rel
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
            Write-Bad ("missing file: {0}" -f $Item.Rel)
            continue
        }
        $Length = (Get-Item -LiteralPath $Path).Length
        if ($Length -le 0) {
            Write-Bad ("empty file: {0}" -f $Item.Rel)
            continue
        }
        if ($Item.Key -and $ManifestHashes.ContainsKey($Item.Key)) {
            $Got = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
            $Want = $ManifestHashes[$Item.Key]
            if ($Got -ne $Want) {
                Write-Bad ("{0}: sha256 mismatch (got {1}, manifest {2})" -f $Item.Rel, $Got.Substring(0,12), $Want.Substring(0,12))
                continue
            }
            Write-Ok ("{0} ({1:N0} bytes, sha256 match)" -f $Item.Rel, $Length)
        } else {
            Write-Ok ("{0} ({1:N0} bytes)" -f $Item.Rel, $Length)
        }
    }

    $GrubCfg = Join-Path $Root 'EFI\BOOT\grub.cfg'
    if (Test-Path -LiteralPath $GrubCfg) {
        $Menu = @(Select-String -LiteralPath $GrubCfg -Pattern '^menuentry' -AllMatches)
        Write-Ok ("grub.cfg present with {0} menu entries" -f $Menu.Count)
    } else {
        Write-Bad 'missing file: EFI\BOOT\grub.cfg'
    }
}

Write-Output ''
if ($script:Failures -eq 0) {
    Write-Output 'RESULT: PASS - the USB media matches the a51 UEFI boot layout.'
    exit 0
} else {
    Write-Output ("RESULT: FAIL - {0} problem(s) found." -f $script:Failures)
    exit 1
}
