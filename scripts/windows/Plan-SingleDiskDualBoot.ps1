[CmdletBinding()]
param(
    [int]$DiskNumber = -1,
    [int]$MinimumAndroidGiB = 0,
    [string]$ProfilePath,
    [string]$OutputPath,
    [switch]$Json
)

$ErrorActionPreference = "Stop"

$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "../..")).Path
if ([string]::IsNullOrWhiteSpace($ProfilePath)) {
    $ProfilePath = Join-Path $ProjectRoot "profiles/xiaomi-book-s-a51.json"
}
$ProfilePath = (Resolve-Path -LiteralPath $ProfilePath).Path
$Profile = Get-Content -LiteralPath $ProfilePath -Raw | ConvertFrom-Json

if ($MinimumAndroidGiB -le 0) {
    $MinimumAndroidGiB = [int]$Profile.dual_boot_policy.minimum_android_gib
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]$identity
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Format-ByteSize {
    param([long]$Bytes)

    if ($Bytes -ge 1TB) { return ("{0:N2} TiB" -f ($Bytes / 1TB)) }
    if ($Bytes -ge 1GB) { return ("{0:N2} GiB" -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ("{0:N1} MiB" -f ($Bytes / 1MB)) }
    return "$Bytes B"
}

function Align-Up {
    param(
        [long]$Value,
        [long]$Alignment
    )

    $remainder = $Value % $Alignment
    if ($remainder -eq 0) { return $Value }
    return $Value + ($Alignment - $remainder)
}

function Align-Down {
    param(
        [long]$Value,
        [long]$Alignment
    )

    return $Value - ($Value % $Alignment)
}

function Get-UnallocatedGaps {
    param(
        [long]$DiskSize,
        [object[]]$Partitions
    )

    $gaps = @()
    $cursor = [long](1MB)
    $sorted = @($Partitions | Sort-Object { [long]$_.Offset })

    foreach ($partition in $sorted) {
        $start = Align-Up ([long]$partition.Offset) 1MB
        if ($start -gt $cursor) {
            $end = Align-Down $start 1MB
            if ($end -gt $cursor) {
                $gaps += [ordered]@{
                    start_offset = [long]$cursor
                    end_offset   = [long]$end
                    size_bytes   = [long]($end - $cursor)
                    size_human   = Format-ByteSize ($end - $cursor)
                }
            }
        }

        $endOfPartition = Align-Up (
            [long]$partition.Offset + [long]$partition.Size
        ) 1MB
        if ($endOfPartition -gt $cursor) {
            $cursor = $endOfPartition
        }
    }

    $tailEnd = Align-Down ([long]$DiskSize - 1MB) 1MB
    if ($tailEnd -gt $cursor) {
        $gaps += [ordered]@{
            start_offset = [long]$cursor
            end_offset   = [long]$tailEnd
            size_bytes   = [long]($tailEnd - $cursor)
            size_human   = Format-ByteSize ($tailEnd - $cursor)
        }
    }

    return $gaps
}

function Get-BitLockerSummary {
    param([string]$DriveLetter)

    try {
        if (-not (Get-Command Get-BitLockerVolume -ErrorAction SilentlyContinue)) {
            return [ordered]@{ available = $false; status = "cmdlet-not-available" }
        }
        $volume = Get-BitLockerVolume -MountPoint "$DriveLetter`:" -ErrorAction Stop
        return [ordered]@{
            available         = $true
            status            = [string]$volume.VolumeStatus
            protection_status = [string]$volume.ProtectionStatus
            encryption_method = [string]$volume.EncryptionMethod
        }
    } catch {
        return [ordered]@{
            available = $false
            status    = "query-failed"
            error     = $_.Exception.Message
        }
    }
}

if (-not (Get-Command Get-Disk -ErrorAction SilentlyContinue)) {
    throw "Storage cmdlets are unavailable. Run on Windows PowerShell 5.1 or PowerShell 7."
}

$systemDriveLetter = $env:SystemDrive.TrimEnd(":")
try {
    if ($DiskNumber -lt 0) {
        $systemPartition = Get-Partition -DriveLetter $systemDriveLetter -ErrorAction Stop
        $DiskNumber = [int]$systemPartition.DiskNumber
    }

    $disk = Get-Disk -Number $DiskNumber -ErrorAction Stop
    $partitions = @(Get-Partition -DiskNumber $DiskNumber -ErrorAction Stop |
        Sort-Object { [long]$_.Offset })
    $volumes = @(Get-Volume -ErrorAction SilentlyContinue |
        Where-Object { $_.DriveLetter } |
        Select-Object DriveLetter, FileSystemLabel, FileSystem, Size, SizeRemaining)
} catch {
    $failure = [ordered]@{
        schema_version         = 1
        generated_at           = (Get-Date).ToString("o")
        project                = "googlebookos-a51-dualboot"
        profile                = $Profile.profile_id
        dry_run                = $true
        destructive_operations = @()
        is_administrator       = Test-IsAdministrator
        target_disk_number     = $DiskNumber
        recommendation         = "blocked"
        reasons                = @(
            "Windows storage metadata is not readable in this process.",
            "Run as Administrator and verify that the Storage CIM provider is available."
        )
        error                  = $_.Exception.Message
        next_gate              = "Stop. Collect the readable inventory before planning any disk change."
    }
    $failureText = $failure | ConvertTo-Json -Depth 8
    if (-not [string]::IsNullOrWhiteSpace($OutputPath)) {
        $resolvedFailureOutput = [IO.Path]::GetFullPath($OutputPath)
        $failureParent = Split-Path -Parent $resolvedFailureOutput
        if ($failureParent) {
            New-Item -ItemType Directory -Path $failureParent -Force | Out-Null
        }
        $failureText | Set-Content -LiteralPath $resolvedFailureOutput -Encoding UTF8
    }
    if ($Json) {
        $failureText
    } else {
        Write-Host "BLOCKED: $($failure.error)" -ForegroundColor Red
        $failure.reasons | ForEach-Object { Write-Host "  - $_" }
        Write-Host "No partition, EFI, BCD or volume changes were made." -ForegroundColor Green
    }
    exit 2
}

$gaps = @(Get-UnallocatedGaps -DiskSize ([long]$disk.Size) -Partitions $partitions)
$minimumBytes = [long]$MinimumAndroidGiB * 1GB
$bestGap = @($gaps | Where-Object { $_.size_bytes -ge $minimumBytes } |
    Sort-Object size_bytes -Descending) | Select-Object -First 1

$windowsPartition = @($partitions |
    Where-Object { $_.DriveLetter -eq $systemDriveLetter }) | Select-Object -First 1
if (-not $windowsPartition) {
    throw "Windows system partition for $env:SystemDrive was not found."
}

$maxShrinkBytes = 0L
$supportedSize = $null
try {
    $supportedSize = Get-PartitionSupportedSize `
        -DiskNumber $DiskNumber `
        -PartitionNumber $windowsPartition.PartitionNumber `
        -ErrorAction Stop
    $maxShrinkBytes = [Math]::Max(
        0L,
        [long]$windowsPartition.Size - [long]$supportedSize.SizeMin
    )
} catch {
    $supportedSizeError = $_.Exception.Message
}

$espGuid = "c12a7328-f81f-11d2-ba4b-00a0c93ec93b"
$espPartitions = @($partitions |
    Where-Object {
        ([string]$_.GptType).Trim("{}").ToLowerInvariant() -eq $espGuid
    } |
    Select-Object DiskNumber, PartitionNumber, Offset, Size, Guid)

$recommendation = "blocked"
$reasons = New-Object System.Collections.Generic.List[string]

if ($disk.PartitionStyle -ne "GPT") {
    $reasons.Add("目标磁盘不是 GPT。")
}
if ($disk.LogicalSectorSize -ne 512) {
    $reasons.Add("目标磁盘逻辑扇区不是 512 字节。")
}
if ($espPartitions.Count -eq 0) {
    $reasons.Add("未发现 EFI System Partition。")
}
if ($windowsPartition.DiskNumber -ne $DiskNumber) {
    $reasons.Add("Windows 系统分区不在目标磁盘。")
}

if ($reasons.Count -eq 0) {
    if ($bestGap) {
        $recommendation = "ready-existing-gap"
    } elseif ($maxShrinkBytes -ge $minimumBytes) {
        $recommendation = "requires-explicit-windows-shrink"
        $reasons.Add("没有足够大的连续未分配区；只能通过用户单独确认缩小 Windows 卷获得空间。")
    } else {
        $reasons.Add(
            "现有最大连续空闲区和 Windows 最大可缩容空间均不足 " +
            "$MinimumAndroidGiB GiB。"
        )
    }
}

$result = [ordered]@{
    schema_version          = 1
    generated_at            = (Get-Date).ToString("o")
    project                 = "googlebookos-a51-dualboot"
    profile                 = $Profile.profile_id
    dry_run                 = $true
    destructive_operations  = @()
    is_administrator        = Test-IsAdministrator
    target_disk             = [ordered]@{
        number              = [int]$disk.Number
        friendly_name       = [string]$disk.FriendlyName
        serial_number       = [string]$disk.SerialNumber
        bus_type            = [string]$disk.BusType
        partition_style     = [string]$disk.PartitionStyle
        size_bytes          = [long]$disk.Size
        size_human          = Format-ByteSize ([long]$disk.Size)
        logical_sector_size = [int]$disk.LogicalSectorSize
        is_boot             = [bool]$disk.IsBoot
        is_system           = [bool]$disk.IsSystem
    }
    secure_boot             = $null
    windows                 = [ordered]@{
        system_drive        = $env:SystemDrive
        partition_number    = [int]$windowsPartition.PartitionNumber
        offset_bytes        = [long]$windowsPartition.Offset
        size_bytes          = [long]$windowsPartition.Size
        size_human          = Format-ByteSize ([long]$windowsPartition.Size)
        guid                = [string]$windowsPartition.Guid
        max_shrink_bytes    = $maxShrinkBytes
        max_shrink_human    = Format-ByteSize $maxShrinkBytes
        supported_size_min  = if ($supportedSize) { [long]$supportedSize.SizeMin } else { $null }
        supported_size_max  = if ($supportedSize) { [long]$supportedSize.SizeMax } else { $null }
        bitlocker           = Get-BitLockerSummary $systemDriveLetter
    }
    efi_partitions          = $espPartitions
    existing_free_gaps      = $gaps
    minimum_android_bytes   = $minimumBytes
    minimum_android_human   = "$MinimumAndroidGiB GiB"
    preferred_free_gap      = $bestGap
    recommendation          = $recommendation
    reasons                 = @($reasons)
    next_gate               = if ($recommendation -eq "ready-existing-gap") {
        "Back up BitLocker recovery key, Windows ESP, GPT and create a bootable Windows rescue disk."
    } elseif ($recommendation -eq "requires-explicit-windows-shrink") {
        "Review the full-disk backup and a separately approved Windows shrink plan."
    } else {
        "Stop. Do not alter the disk."
    }
}

try {
    $result.secure_boot = Confirm-SecureBootUEFI -ErrorAction Stop
} catch {
    $result.secure_boot = "unknown"
}

$jsonText = $result | ConvertTo-Json -Depth 12
if (-not [string]::IsNullOrWhiteSpace($OutputPath)) {
    $resolvedOutput = [IO.Path]::GetFullPath($OutputPath)
    $outputParent = Split-Path -Parent $resolvedOutput
    if ($outputParent) {
        New-Item -ItemType Directory -Path $outputParent -Force | Out-Null
    }
    $jsonText | Set-Content -LiteralPath $resolvedOutput -Encoding UTF8
}

if ($Json) {
    $jsonText
} else {
    Write-Host ""
    Write-Host "=== GooglebookOS a51 single-disk plan (read-only) ===" -ForegroundColor Cyan
    Write-Host "Disk: $($disk.Number) $($disk.FriendlyName) ($($result.target_disk.size_human))"
    Write-Host "Windows: $env:SystemDrive at $($result.windows.offset_bytes), $($result.windows.size_human)"
    Write-Host "BitLocker: $($result.windows.bitlocker.status)"
    Write-Host "Maximum possible shrink: $($result.windows.max_shrink_human)"
    Write-Host "Minimum Android allocation: $MinimumAndroidGiB GiB"
    Write-Host ""
    if ($gaps.Count -eq 0) {
        Write-Host "No unallocated gaps found."
    } else {
        Write-Host "Unallocated gaps:"
        foreach ($gap in $gaps) {
            Write-Host "  $($gap.size_human) at byte $($gap.start_offset)"
        }
    }
    Write-Host ""
    Write-Host "Recommendation: $recommendation" -ForegroundColor Yellow
    foreach ($reason in $reasons) {
        Write-Host "  - $reason"
    }
    Write-Host "Next gate: $($result.next_gate)"
    Write-Host ""
    Write-Host "No partition, EFI, BCD or volume changes were made." -ForegroundColor Green
}

