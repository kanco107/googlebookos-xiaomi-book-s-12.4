[CmdletBinding()]
param(
    [string]$OutputDirectory,
    [switch]$BackupGpt
)

$ErrorActionPreference = "Continue"

$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "../..")).Path
if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
    $OutputDirectory = Join-Path $ProjectRoot "artifacts/host-inventory"
}

$Timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
$TargetDirectory = Join-Path $OutputDirectory $Timestamp
New-Item -ItemType Directory -Path $TargetDirectory -Force | Out-Null

$Summary = [ordered]@{
    schema_version      = 1
    collected_at        = (Get-Date).ToString("o")
    computer_name       = $env:COMPUTERNAME
    user                = $env:USERNAME
    is_administrator    = $false
    processor_arch      = $env:PROCESSOR_ARCHITECTURE
    processor_id        = $env:PROCESSOR_IDENTIFIER
    logical_processors  = $env:NUMBER_OF_PROCESSORS
    system_drive        = $env:SystemDrive
    bios                = $null
    processor           = $null
    secure_boot         = $null
    bitlocker           = @()
    disks               = @()
    partitions          = @()
    volumes             = @()
    efi_partitions      = @()
    recovery            = $null
    gpt_backup          = $null
    errors              = @()
}

function Add-CollectionError {
    param(
        [string]$Context,
        [string]$Message
    )

    $Summary.errors += [ordered]@{
        context = $Context
        message = $Message
    }
}

function Invoke-TextCapture {
    param(
        [string]$Name,
        [string]$FilePath,
        [string]$Command,
        [string[]]$Arguments = @()
    )

    try {
        $output = & $Command @Arguments 2>&1
        $exitCode = $LASTEXITCODE
        $output | Set-Content -LiteralPath (Join-Path $TargetDirectory $FilePath) -Encoding UTF8
        if ($exitCode -ne 0) {
            Add-CollectionError $Name "Exit code $exitCode"
        }
    } catch {
        Add-CollectionError $Name $_.Exception.Message
    }
}

function Backup-GptSectors {
    param(
        [object]$Disk
    )

    if ($Disk.PartitionStyle -ne "GPT") {
        return [ordered]@{
            supported = $false
            reason    = "Disk is not GPT"
        }
    }

    $sectorSize = [int]$Disk.LogicalSectorSize
    $backupBytes = [long](34 * $sectorSize)
    $diskBytes = [long]$Disk.Size
    $path = "\\.\PhysicalDrive$($Disk.Number)"
    $primaryPath = Join-Path $TargetDirectory "gpt-primary-sector0-33.bin"
    $backupPath = Join-Path $TargetDirectory "gpt-backup-last34.bin"

    try {
        $stream = [IO.File]::Open(
            $path,
            [IO.FileMode]::Open,
            [IO.FileAccess]::Read,
            [IO.FileShare]::ReadWrite
        )
        try {
            $primary = New-Object byte[] $backupBytes
            $read = $stream.Read($primary, 0, $primary.Length)
            if ($read -ne $primary.Length) {
                throw "Short GPT primary read: $read/$($primary.Length)"
            }
            [IO.File]::WriteAllBytes($primaryPath, $primary)

            $stream.Position = $diskBytes - $backupBytes
            $backup = New-Object byte[] $backupBytes
            $read = $stream.Read($backup, 0, $backup.Length)
            if ($read -ne $backup.Length) {
                throw "Short GPT backup read: $read/$($backup.Length)"
            }
            [IO.File]::WriteAllBytes($backupPath, $backup)
        } finally {
            $stream.Dispose()
        }

        return [ordered]@{
            supported          = $true
            disk_number        = $Disk.Number
            logical_sector     = $sectorSize
            primary_file       = Split-Path -Leaf $primaryPath
            primary_sha256     = (Get-FileHash -LiteralPath $primaryPath -Algorithm SHA256).Hash.ToLowerInvariant()
            backup_file        = Split-Path -Leaf $backupPath
            backup_sha256      = (Get-FileHash -LiteralPath $backupPath -Algorithm SHA256).Hash.ToLowerInvariant()
        }
    } catch {
        Add-CollectionError "GPT raw backup" $_.Exception.Message
        return [ordered]@{
            supported = $false
            reason    = $_.Exception.Message
        }
    }
}

try {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]$identity
    $Summary.is_administrator = $principal.IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator
    )
} catch {
    Add-CollectionError "Administrator identity" $_.Exception.Message
}

try {
    $Summary.bios = Get-ItemProperty -Path "HKLM:\HARDWARE\DESCRIPTION\System\BIOS" |
        Select-Object SystemManufacturer, SystemProductName, SystemVersion,
            BIOSVendor, BIOSVersion, BIOSReleaseDate, BaseBoardManufacturer,
            BaseBoardProduct, BaseBoardVersion
} catch {
    Add-CollectionError "BIOS registry" $_.Exception.Message
}

try {
    $Summary.processor = Get-ItemProperty -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" |
        Select-Object ProcessorNameString, Identifier, VendorIdentifier, "~MHz"
} catch {
    Add-CollectionError "Processor registry" $_.Exception.Message
}

try {
    $Summary.secure_boot = Confirm-SecureBootUEFI -ErrorAction Stop
} catch {
    Add-CollectionError "Secure Boot" $_.Exception.Message
}

try {
    if (Get-Command Get-BitLockerVolume -ErrorAction SilentlyContinue) {
        $Summary.bitlocker = @(Get-BitLockerVolume -ErrorAction Stop |
            Select-Object MountPoint, VolumeStatus, ProtectionStatus,
                EncryptionMethod, AutoUnlockEnabled, KeyProtector)
    }
} catch {
    Add-CollectionError "BitLocker" $_.Exception.Message
}

try {
    $Summary.disks = @(Get-Disk -ErrorAction Stop |
        Select-Object Number, FriendlyName, SerialNumber, Path, BusType,
            PartitionStyle, OperationalStatus, HealthStatus, Size,
            LogicalSectorSize, IsBoot, IsSystem, IsReadOnly, IsOffline)
} catch {
    Add-CollectionError "Get-Disk" $_.Exception.Message
}

try {
    $Summary.partitions = @(Get-Partition -ErrorAction Stop |
        Select-Object DiskNumber, PartitionNumber, DriveLetter, Type, GptType,
            Guid, Offset, Size, IsBoot, IsSystem, IsActive, IsHidden,
            IsReadOnly, MbrType)
} catch {
    Add-CollectionError "Get-Partition" $_.Exception.Message
}

try {
    $Summary.volumes = @(Get-Volume -ErrorAction Stop |
        Select-Object DriveLetter, FileSystemLabel, FileSystem, FileSystemType,
            DriveType, HealthStatus, Size, SizeRemaining, UniqueId)
} catch {
    Add-CollectionError "Get-Volume" $_.Exception.Message
}

try {
    $espGuid = "{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}"
    $Summary.efi_partitions = @($Summary.partitions |
        Where-Object { ([string]$_.GptType).Trim("{}").ToLowerInvariant() -eq $espGuid.Trim("{}") } |
        Select-Object DiskNumber, PartitionNumber, Guid, Offset, Size, IsHidden)
} catch {
    Add-CollectionError "EFI partition discovery" $_.Exception.Message
}

try {
    $reagent = reagentc.exe /info 2>&1
    $reagentExit = $LASTEXITCODE
    $reagent | Set-Content -LiteralPath (Join-Path $TargetDirectory "reagentc.txt") -Encoding UTF8
    $Summary.recovery = [ordered]@{
        exit_code = $reagentExit
        output    = ($reagent -join "`n")
    }
} catch {
    Add-CollectionError "reagentc" $_.Exception.Message
}

Invoke-TextCapture "bcdedit firmware" "bcd-firmware.txt" "bcdedit.exe" @("/enum", "firmware")
Invoke-TextCapture "bcdedit all" "bcd-all.txt" "bcdedit.exe" @("/enum", "all")
Invoke-TextCapture "powercfg availability" "powercfg-a.txt" "powercfg.exe" @("/a")
Invoke-TextCapture "mountvol" "mountvol.txt" "mountvol.exe"
Invoke-TextCapture "Windows version" "winver.txt" "cmd.exe" @("/c", "ver")
Invoke-TextCapture "SystemInfo" "systeminfo.txt" "systeminfo.exe"

if ($BackupGpt) {
    $systemDriveLetter = $env:SystemDrive.TrimEnd(":")
    $systemPartition = @($Summary.partitions |
        Where-Object { $_.DriveLetter -eq $systemDriveLetter }) | Select-Object -First 1
    if ($systemPartition) {
        $systemDisk = @($Summary.disks |
            Where-Object { $_.Number -eq $systemPartition.DiskNumber }) | Select-Object -First 1
        if ($systemDisk) {
            $Summary.gpt_backup = Backup-GptSectors -Disk $systemDisk
        } else {
            Add-CollectionError "GPT raw backup" "System disk metadata not found."
        }
    } else {
        Add-CollectionError "GPT raw backup" "System partition not found."
    }
}

try {
    $Summary |
        ConvertTo-Json -Depth 12 |
        Set-Content -LiteralPath (Join-Path $TargetDirectory "summary.json") -Encoding UTF8
} catch {
    Add-CollectionError "Write summary" $_.Exception.Message
}

Write-Output $TargetDirectory
if ($Summary.errors.Count -gt 0) {
    Write-Warning "Inventory completed with $($Summary.errors.Count) collection error(s). See summary.json."
}

