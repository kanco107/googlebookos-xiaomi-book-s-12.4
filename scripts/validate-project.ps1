[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"

$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$RequiredFiles = @(
    "README.md",
    "AGENTS.md",
    "AGENT_START_HERE.md",
    "STATUS.md",
    "PROJECT_PLAN.md",
    "REFERENCE_PROJECTS.md",
    "profiles/xiaomi-book-s-a51.json",
    "config/community-projects.json",
    "provenance/source-lock.json",
    "docs/source-audit.md",
    "docs/community-assessment.md",
    "docs/googlebookos-adaptation.md",
    "docs/single-disk-dualboot.md",
    "docs/verification.md",
    "docs/current-target-layout.md",
    "docs/backlog.md",
    "docs/decisions/0001-googlebookos-product-baseline.md",
    "docs/decisions/0002-windows-preserving-layout.md",
    "docs/decisions/0003-a51-identifiers.md",
    "scripts/windows/Collect-DeviceInventory.ps1",
    "scripts/windows/Plan-SingleDiskDualBoot.ps1",
    "scripts/linux/CollectDeviceInfo.sh",
    "scripts/verify_image.py",
    "tests/test_verify_image.py",
    "scripts/validate-project.ps1"
)

$MissingFiles = @()
foreach ($RelativePath in $RequiredFiles) {
    if (-not (Test-Path -LiteralPath (Join-Path $ProjectRoot $RelativePath) -PathType Leaf)) {
        $MissingFiles += $RelativePath
    }
}
if ($MissingFiles.Count -gt 0) {
    throw "Missing required files:`n$($MissingFiles -join "`n")"
}

$JsonFiles = @(Get-ChildItem -LiteralPath $ProjectRoot -Recurse -File -Filter "*.json" |
    Where-Object { $_.FullName -notmatch "[\\/](artifacts|ref-[^\\/]+)[\\/]" })
foreach ($JsonFile in $JsonFiles) {
    try {
        $null = Get-Content -LiteralPath $JsonFile.FullName -Raw | ConvertFrom-Json
    } catch {
        throw "Invalid JSON: $($JsonFile.FullName): $($_.Exception.Message)"
    }
}

$ProfilePath = Join-Path $ProjectRoot "profiles/xiaomi-book-s-a51.json"
$Profile = Get-Content -LiteralPath $ProfilePath -Raw | ConvertFrom-Json
if ($Profile.target.soc -ne "sc8180x") {
    throw "Profile SoC must be sc8180x."
}
if ($Profile.boot.efi_partition_name -ne "A51ESP") {
    throw "Profile EFI partition must be A51ESP."
}
if ($Profile.dual_boot_policy.windows_esp_write_policy -ne "read-only") {
    throw "Windows ESP policy must remain read-only."
}
if ($Profile.dual_boot_policy.windows_boot_manager_policy -ne "preserve-and-default-first") {
    throw "Windows Boot Manager policy must remain preserved and default."
}
if ([bool]$Profile.dual_boot_policy.automatic_partition_resize) {
    throw "Automatic partition resize must remain disabled."
}
if ([bool]$Profile.dual_boot_policy.allow_full_disk_erase_on_windows_disk) {
    throw "Full-disk erase on the Windows disk must remain disabled."
}

$RequiredPartitions = @($Profile.partitions.required)
foreach ($Name in @("A51ESP", "super", "metadata", "misc", "userdata")) {
    if ($RequiredPartitions -notcontains $Name) {
        throw "Profile is missing required partition: $Name"
    }
}

$SourceAudit = Get-Content -LiteralPath (Join-Path $ProjectRoot "docs/source-audit.md") -Raw
$AuditedFiles = @(
    ".gitattributes",
    ".gitignore",
    "AGENT_START_HERE.md",
    "ANDROID_ROADMAP_AND_COMMUNITY_RESEARCH.md",
    "DEVICE_STATUS_AND_ANDROID_REPORT.md",
    "PROJECT_PLAN.md",
    "README.md",
    "STATUS.md",
    "AndroidBoard.mk",
    "AndroidProducts.mk",
    "BoardConfig.mk",
    "compatibility_matrix.xml",
    "device.mk",
    "firmware/README.md",
    "fstab.a51",
    "init.a51.rc",
    "init.a51.usb.rc",
    "lineage_a51.mk",
    "manifest.xml",
    "permissions/tablet_core_hardware.xml",
    "prebuilt-kernel/README.md",
    "device/xiaomi/a51/README.md",
    "sepolicy/file_contexts",
    "sepolicy/genfs_contexts",
    "sepolicy/property_contexts",
    "sepolicy/service_contexts",
    "ueventd.a51.rc",
    "vendorsetup.sh",
    "docs/android-port-gap.md",
    "docs/backlog.md",
    "docs/boot-chain.md",
    "docs/bringup-log.md",
    "docs/build-environment.md",
    "docs/decisions/0001-project-baseline.md",
    "docs/decisions/0002-usb-device-mode.md",
    "docs/decisions/0003-windows-android-dual-boot.md",
    "docs/hardware-matrix.md",
    "docs/linux-kernel-validation-handoff.md",
    "docs/reference-repositories.md",
    "docs/source-sync.md",
    "docs/target-inventory.md",
    "kernel/config/android-sc8180x.fragment",
    "kernel/experiments/README.md",
    "kernel/experiments/rtc/0001-use-uefi-rtc-info.patch",
    "kernel/experiments/rtc/0002-allow-direct-rtc-set.patch",
    "kernel/experiments/rtc/README.md",
    "kernel/experiments/usb/a51-usb-prim-peripheral.dtso",
    "kernel/experiments/usb/a51-usb-sec-peripheral.dtso",
    "kernel/experiments/usb/README.md",
    "kernel/patches/README.md",
    "kernel/source.lock",
    "manifests/local_manifest_a51.xml",
    "scripts/android/bootstrap-tree.sh",
    "scripts/handoff/export-project.ps1",
    "scripts/kernel/build-android-kernel.sh",
    "scripts/kernel/check-config.sh",
    "scripts/kernel/fetch-source.sh",
    "scripts/target/check-rtc.sh",
    "scripts/target/check-usb-device.sh",
    "scripts/target/collect-linux-info.sh",
    "scripts/validate-project.ps1",
    "scripts/windows/collect-target-info.ps1"
)
if ($AuditedFiles.Count -ne 62) {
    throw "Source audit inventory is not 62 files: $($AuditedFiles.Count)"
}
$MissingAuditEntries = @($AuditedFiles | Where-Object { $SourceAudit -notmatch [regex]::Escape($_) })
if ($MissingAuditEntries.Count -gt 0) {
    throw "Source audit is missing entries:`n$($MissingAuditEntries -join "`n")"
}

$References = Get-Content -LiteralPath (Join-Path $ProjectRoot "REFERENCE_PROJECTS.md") -Raw
foreach ($Url in @(
    "https://github.com/lhf1a/googlebookos_surface_pro_x",
    "https://github.com/CerteKim/linux-a51",
    "https://github.com/CerteKim/zcc-aur",
    "https://github.com/CerteKim/iris-vaapi-sc8180",
    "https://github.com/robertijtsma/surface-pro-x-sq2-linux",
    "https://github.com/gaokun3-dev/gaokun-android"
)) {
    if (-not $References.Contains($Url)) {
        throw "Reference project is missing: $Url"
    }
}

$PlanningScripts = @(
    Get-ChildItem -LiteralPath (Join-Path $ProjectRoot "scripts/windows") -Filter "*.ps1"
)
$ForbiddenMutations = @(
    "Resize-Partition",
    "Remove-Partition",
    "New-Partition",
    "Format-Volume",
    "Set-Disk",
    "Clear-Disk",
    "Initialize-Disk",
    "Remove-PartitionAccessPath",
    "Add-PartitionAccessPath"
)
foreach ($ScriptFile in $PlanningScripts) {
    $Text = Get-Content -LiteralPath $ScriptFile.FullName -Raw
    if ($ScriptFile.Name -eq "A51-DualBoot-Installer.ps1") {
        # Explicit G6 interactive GUI installer: verify mandatory safety guards are present.
        foreach ($Guard in @("BackupGpt", "MessageBox", "manage-bde")) {
            if (-not $Text.Contains($Guard)) {
                throw "Interactive dual-boot installer is missing required safety guard: $Guard"
            }
        }
        continue
    }
    foreach ($Token in $ForbiddenMutations) {
        if ($Text.Contains($Token)) {
            throw "Current project phase must remain read-only; $($ScriptFile.Name) contains $Token"
        }
    }
    if ($Text -match "(?i)bcdedit\.exe[^\r\n]*(/set|/delete|/copy|/create|/import|/export)") {
        throw "Current project phase must remain read-only; $($ScriptFile.Name) contains a BCD write command."
    }
}

$PowerShellFiles = @(
    Get-ChildItem -LiteralPath (Join-Path $ProjectRoot "scripts") -Recurse -Filter "*.ps1"
)
foreach ($PowerShellFile in $PowerShellFiles) {
    $Tokens = $null
    $Errors = $null
    [System.Management.Automation.Language.Parser]::ParseFile(
        $PowerShellFile.FullName,
        [ref]$Tokens,
        [ref]$Errors
    ) | Out-Null
    if ($Errors.Count -gt 0) {
        throw "PowerShell syntax error in $($PowerShellFile.FullName): $($Errors[0].Message)"
    }
}

Write-Output "Project validation passed."
Write-Output "Project root: $ProjectRoot"
Write-Output "Required files: $($RequiredFiles.Count)"
Write-Output "JSON files: $($JsonFiles.Count)"
Write-Output "Audited original files: $($AuditedFiles.Count)"
Write-Output "Read-only Windows scripts: $($PlanningScripts.Count)"

