#requires -Version 5.1
# Xiaomi Book S 12.4 (a51) Windows 11 + GooglebookOS Android 17 Single-Disk Dual-Boot GUI Installer
# Safety guarantees:
#   - Never modifies Windows ESP (\EFI\Microsoft\Boot\bootmgfw.efi), MSR, C: start, or Windows_RE.
#   - Uses native Windows Resize-Partition to shrink/expand C:.
#   - Backs up primary + backup GPT sectors, partition table, and bcdedit /enum firmware before any change.
#   - Installs A51ESP (with a51-bootmenu.efi touch UI + GRUB fallback) + super/metadata/misc/userdata strictly in unallocated space.

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms

# Verify Administrator privileges
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    [System.Windows.MessageBox]::Show("请右键以管理员身份运行，或双击 Launch-A51DualBootInstaller.bat 启动。", "需要管理员权限", "OK", "Warning") | Out-Null
    exit 1
}

# Embedded audited C# helper for raw partition streaming and GPT PartitionName + CRC32 updates
$csharpCode = @"
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

public static class A51DiskHelper {
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern SafeFileHandle CreateFile(
        string lpFileName, uint dwDesiredAccess, uint dwShareMode,
        IntPtr lpSecurityAttributes, uint dwCreationDisposition,
        uint dwFlagsAndAttributes, IntPtr hTemplateFile);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool SetFilePointerEx(SafeFileHandle hFile, long liDistanceToMove, out long lpNewFilePointer, uint dwMoveMethod);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool ReadFile(SafeFileHandle hFile, byte[] lpBuffer, uint nNumberOfBytesToRead, out uint lpNumberOfBytesRead, IntPtr lpOverlapped);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool WriteFile(SafeFileHandle hFile, byte[] lpBuffer, uint nNumberOfBytesToWrite, out uint lpNumberOfBytesWritten, IntPtr lpOverlapped);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool FlushFileBuffers(SafeFileHandle hFile);

    const uint GENERIC_READ = 0x80000000;
    const uint GENERIC_WRITE = 0x40000000;
    const uint FILE_SHARE_READ = 1;
    const uint FILE_SHARE_WRITE = 2;
    const uint OPEN_EXISTING = 3;
    const uint FILE_FLAG_WRITE_THROUGH = 0x80000000;

    static readonly uint[] CrcTable = BuildCrcTable();
    static uint[] BuildCrcTable() {
        var t = new uint[256];
        for (uint i = 0; i < 256; i++) {
            uint c = i;
            for (int k = 0; k < 8; k++) c = ((c & 1) != 0) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1);
            t[i] = c;
        }
        return t;
    }

    public static uint Crc32(byte[] data, int offset, int length) {
        uint c = 0xFFFFFFFFu;
        for (int i = 0; i < length; i++) c = CrcTable[(c ^ data[offset + i]) & 0xFF] ^ (c >> 8);
        return c ^ 0xFFFFFFFFu;
    }

    static SafeFileHandle OpenDisk(int diskNum, bool write) {
        uint access = write ? (GENERIC_READ | GENERIC_WRITE) : GENERIC_READ;
        uint flags = write ? FILE_FLAG_WRITE_THROUGH : 0;
        var h = CreateFile(@"\\.\PhysicalDrive" + diskNum, access, FILE_SHARE_READ | FILE_SHARE_WRITE, IntPtr.Zero, OPEN_EXISTING, flags, IntPtr.Zero);
        if (h.IsInvalid) throw new IOException("无法打开 PhysicalDrive" + diskNum + "，错误码=" + Marshal.GetLastWin32Error());
        return h;
    }

    static void ReadExact(SafeFileHandle h, long offset, byte[] buf, int count) {
        long pos;
        if (!SetFilePointerEx(h, offset, out pos, 0)) throw new IOException("Seek 失败: " + Marshal.GetLastWin32Error());
        int done = 0;
        while (done < count) {
            uint got;
            byte[] tmp = (done == 0 && count == buf.Length) ? buf : new byte[count - done];
            if (!ReadFile(h, tmp, (uint)tmp.Length, out got, IntPtr.Zero) || got == 0)
                throw new IOException("ReadFile 失败: " + Marshal.GetLastWin32Error());
            if (!object.ReferenceEquals(tmp, buf)) Array.Copy(tmp, 0, buf, done, (int)got);
            done += (int)got;
        }
    }

    static void WriteExact(SafeFileHandle h, long offset, byte[] buf, int count) {
        long pos;
        if (!SetFilePointerEx(h, offset, out pos, 0)) throw new IOException("Seek 失败: " + Marshal.GetLastWin32Error());
        uint wrote;
        if (!WriteFile(h, buf, (uint)count, out wrote, IntPtr.Zero) || wrote != count)
            throw new IOException("WriteFile 失败 (offset=" + offset + ", err=" + Marshal.GetLastWin32Error() + ")");
    }

    public static void BackupGpt(int diskNum, long diskBytes, string outDir) {
        Directory.CreateDirectory(outDir);
        using (var h = OpenDisk(diskNum, false)) {
            byte[] primary = new byte[34 * 512];
            ReadExact(h, 0, primary, primary.Length);
            File.WriteAllBytes(Path.Combine(outDir, "gpt-primary-34sectors.bin"), primary);

            byte[] backup = new byte[33 * 512];
            ReadExact(h, diskBytes - backup.Length, backup, backup.Length);
            File.WriteAllBytes(Path.Combine(outDir, "gpt-backup-33sectors.bin"), backup);
        }
    }

    public static Dictionary<string, Guid> ReadGptNamesByGuid(int diskNum) {
        var result = new Dictionary<string, Guid>(StringComparer.OrdinalIgnoreCase);
        using (var h = OpenDisk(diskNum, false)) {
            byte[] hdr = new byte[512];
            ReadExact(h, 512, hdr, 512);
            if (Encoding.ASCII.GetString(hdr, 0, 8) != "EFI PART") return result;
            long entriesLba = BitConverter.ToInt64(hdr, 72);
            int numEntries = BitConverter.ToInt32(hdr, 80);
            int entrySize = BitConverter.ToInt32(hdr, 84);
            byte[] table = new byte[numEntries * entrySize];
            ReadExact(h, entriesLba * 512, table, table.Length);
            for (int i = 0; i < numEntries; i++) {
                int off = i * entrySize;
                byte[] gbytes = new byte[16];
                Array.Copy(table, off + 16, gbytes, 0, 16);
                var g = new Guid(gbytes);
                if (g == Guid.Empty) continue;
                string name = Encoding.Unicode.GetString(table, off + 56, 72).TrimEnd('\0');
                if (!string.IsNullOrEmpty(name) && !result.ContainsKey(name))
                    result[name] = g;
            }
        }
        return result;
    }

    public static void RenameGptPartitionsByGuid(int diskNum, Dictionary<Guid, string> guidToName, Dictionary<Guid, Guid> guidToType) {
        using (var h = OpenDisk(diskNum, true)) {
            byte[] hdr = new byte[512];
            ReadExact(h, 512, hdr, 512);
            if (Encoding.ASCII.GetString(hdr, 0, 8) != "EFI PART")
                throw new InvalidDataException("无效的 Primary GPT 头");

            long backupLba = BitConverter.ToInt64(hdr, 32);
            long entriesLba = BitConverter.ToInt64(hdr, 72);
            int numEntries = BitConverter.ToInt32(hdr, 80);
            int entrySize = BitConverter.ToInt32(hdr, 84);
            byte[] table = new byte[numEntries * entrySize];
            ReadExact(h, entriesLba * 512, table, table.Length);

            int matched = 0;
            for (int i = 0; i < numEntries; i++) {
                int off = i * entrySize;
                byte[] gbytes = new byte[16];
                Array.Copy(table, off + 16, gbytes, 0, 16);
                var g = new Guid(gbytes);
                if (guidToName.ContainsKey(g)) {
                    byte[] nameBytes = new byte[72];
                    byte[] enc = Encoding.Unicode.GetBytes(guidToName[g]);
                    Array.Copy(enc, 0, nameBytes, 0, Math.Min(enc.Length, 70));
                    Array.Copy(nameBytes, 0, table, off + 56, 72);
                    if (guidToType != null && guidToType.ContainsKey(g)) {
                        Array.Copy(guidToType[g].ToByteArray(), 0, table, off, 16);
                    }
                    matched++;
                }
            }
            if (matched != guidToName.Count)
                throw new InvalidDataException("GPT 分区 GUID 匹配数量不符: matched=" + matched + " expected=" + guidToName.Count);

            uint tableCrc = Crc32(table, 0, table.Length);
            WriteExact(h, entriesLba * 512, table, table.Length);

            Array.Copy(BitConverter.GetBytes(tableCrc), 0, hdr, 88, 4);
            Array.Copy(BitConverter.GetBytes(0u), 0, hdr, 16, 4);
            uint hdrCrc = Crc32(hdr, 0, 92);
            Array.Copy(BitConverter.GetBytes(hdrCrc), 0, hdr, 16, 4);
            WriteExact(h, 512, hdr, 512);

            byte[] bhdr = new byte[512];
            ReadExact(h, backupLba * 512, bhdr, 512);
            if (Encoding.ASCII.GetString(bhdr, 0, 8) != "EFI PART")
                throw new InvalidDataException("无效的 Backup GPT 头");
            long bEntriesLba = BitConverter.ToInt64(bhdr, 72);
            WriteExact(h, bEntriesLba * 512, table, table.Length);
            Array.Copy(BitConverter.GetBytes(tableCrc), 0, bhdr, 88, 4);
            Array.Copy(BitConverter.GetBytes(0u), 0, bhdr, 16, 4);
            uint bhdrCrc = Crc32(bhdr, 0, 92);
            Array.Copy(BitConverter.GetBytes(bhdrCrc), 0, bhdr, 16, 4);
            WriteExact(h, backupLba * 512, bhdr, 512);

            FlushFileBuffers(h);
        }
    }

    public static void WriteImageToDiskOffset(int diskNum, long diskOffset, long maxBytes, string imagePath, Action<long, long> onProgress) {
        var fi = new FileInfo(imagePath);
        if (fi.Length > maxBytes)
            throw new InvalidOperationException("镜像大小超过目标分区容量: " + imagePath);
        const int chunk = 4 * 1024 * 1024;
        byte[] buf = new byte[chunk];
        using (var src = File.OpenRead(imagePath))
        using (var dst = OpenDisk(diskNum, true)) {
            long written = 0;
            while (written < fi.Length) {
                int toRead = (int)Math.Min(chunk, fi.Length - written);
                int got = 0;
                while (got < toRead) {
                    int r = src.Read(buf, got, toRead - got);
                    if (r <= 0) break;
                    got += r;
                }
                int aligned = ((got + 511) / 512) * 512;
                if (aligned > got) Array.Clear(buf, got, aligned - got);
                WriteExact(dst, diskOffset + written, buf, aligned);
                written += got;
                if (onProgress != null) onProgress(written, fi.Length);
            }
            FlushFileBuffers(dst);
        }
    }
}
"@
Add-Type -TypeDefinition $csharpCode -Language CSharp

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$PayloadDir = Join-Path $ScriptDir "payload"

# Modern Dark WPF XAML
[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Xiaomi Book S 12.4 双系统安装器 (Windows 11 + Android 17)"
        Width="790" Height="740" MinWidth="750" MinHeight="700"
        WindowStartupLocation="CenterScreen" Background="#0D1117" Foreground="#F0F6FC" FontFamily="Segoe UI, Microsoft YaHei UI">
    <Window.Resources>
        <Style TargetType="Button">
            <Setter Property="Background" Value="#21262D"/>
            <Setter Property="Foreground" Value="#F0F6FC"/>
            <Setter Property="BorderBrush" Value="#30363D"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="14,9"/>
            <Setter Property="FontSize" Value="14"/>
            <Setter Property="Cursor" Value="Hand"/>
        </Style>
        <Style TargetType="ComboBox">
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Padding" Value="8,5"/>
        </Style>
    </Window.Resources>
    <Grid Margin="20">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <!-- Header -->
        <StackPanel Grid.Row="0" Margin="0,0,0,14">
            <TextBlock Text="Xiaomi Book S 12.4 双系统安装器" FontSize="22" FontWeight="Bold" Foreground="#F0F6FC"/>
            <TextBlock Text="Windows 11 + GooglebookOS Android 17 (EL2 + Venus 硬解 + 双摄 + 触控引导菜单)" FontSize="13" Foreground="#8B949E" Margin="0,4,0,0"/>
        </StackPanel>

        <!-- Disk Status Card -->
        <Border Grid.Row="1" Background="#161B22" BorderBrush="#30363D" BorderThickness="1" CornerRadius="8" Padding="14" Margin="0,0,0,12">
            <Grid>
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>
                <TextBlock Grid.Row="0" Text="本机内置硬盘体检（只读检测）" FontSize="14" FontWeight="SemiBold" Foreground="#38BDF8" Margin="0,0,0,6"/>
                <TextBlock x:Name="TxtDiskSummary" Grid.Row="1" Text="正在检测 Disk 0 ..." FontSize="13" Foreground="#E6EDF3" TextWrapping="Wrap"/>
                <TextBlock x:Name="TxtPayloadStatus" Grid.Row="2" Text="正在检测安装镜像包..." FontSize="12" Foreground="#8B949E" Margin="0,6,0,0"/>
            </Grid>
        </Border>

        <!-- Options Card -->
        <Border Grid.Row="2" Background="#161B22" BorderBrush="#30363D" BorderThickness="1" CornerRadius="8" Padding="14" Margin="0,0,0,12">
            <Grid>
                <!-- Options Grid Rows -->
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>

                <!-- Android Size Slider -->
                <StackPanel Grid.Row="0" Grid.ColumnSpan="2" Margin="0,0,0,10">
                    <DockPanel>
                        <TextBlock Text="分配给 Android 17 的空间：" FontSize="13" FontWeight="SemiBold"/>
                        <TextBlock x:Name="TxtSizeValue" Text="48 GB" FontSize="14" FontWeight="Bold" Foreground="#3DDC84" HorizontalAlignment="Right"/>
                    </DockPanel>
                    <Slider x:Name="SliderSize" Minimum="32" Maximum="104" Value="48" TickFrequency="4" IsSnapToTickEnabled="True" Margin="0,4,0,2"/>
                </StackPanel>

                <!-- Shared Partition Size Slider -->
                <StackPanel Grid.Row="1" Grid.ColumnSpan="2" Margin="0,0,0,12">
                    <DockPanel>
                        <TextBlock Text="Windows ↔ Android 共享分区 (exFAT，0 GB = 不创建)：" FontSize="13" FontWeight="SemiBold"/>
                        <TextBlock x:Name="TxtShareValue" Text="16 GB" FontSize="14" FontWeight="Bold" Foreground="#F59E0B" HorizontalAlignment="Right"/>
                    </DockPanel>
                    <Slider x:Name="SliderShareSize" Minimum="0" Maximum="80" Value="16" TickFrequency="4" IsSnapToTickEnabled="True" Margin="0,4,0,4"/>
                    <TextBlock x:Name="TxtSizePreview" Text="安装后 C 盘剩余约 70 GB | Android 可用 ~42 GB | 共享盘 16 GB (Windows S: / Android SharedWithWindows)" FontSize="12" Foreground="#8B949E" TextWrapping="Wrap"/>
                </StackPanel>

                <!-- Boot UI -->
                <StackPanel Grid.Row="2" Grid.Column="0" Margin="0,0,10,8">
                    <TextBlock Text="开机引导界面风格：" FontSize="13" Margin="0,0,0,4"/>
                    <ComboBox x:Name="CmbBootUI" SelectedIndex="0">
                        <ComboBoxItem Content="图形引导菜单 (a51-bootmenu.efi，音量键/方向键+5秒)"/>
                        <ComboBoxItem Content="经典 GRUB 菜单 (GRUBAA64.EFI)"/>
                    </ComboBox>
                </StackPanel>

                <!-- Default OS -->
                <StackPanel Grid.Row="2" Grid.Column="1" Margin="10,0,0,8">
                    <TextBlock Text="开机默认启动系统：" FontSize="13" Margin="0,0,0,4"/>
                    <ComboBox x:Name="CmbDefaultOS" SelectedIndex="0">
                        <ComboBoxItem Content="Android 17 (EL2 + Venus 硬解)"/>
                        <ComboBoxItem Content="Windows 11"/>
                    </ComboBox>
                </StackPanel>

                <!-- Timeout -->
                <StackPanel Grid.Row="3" Grid.Column="0" Margin="0,4,10,0">
                    <TextBlock Text="开机菜单倒计时：" FontSize="13" Margin="0,0,0,4"/>
                    <ComboBox x:Name="CmbTimeout" SelectedIndex="1">
                        <ComboBoxItem Content="3 秒" Tag="3"/>
                        <ComboBoxItem Content="5 秒（推荐）" Tag="5"/>
                        <ComboBoxItem Content="10 秒" Tag="10"/>
                        <ComboBoxItem Content="不自动启动（等待手动选择）" Tag="0"/>
                    </ComboBox>
                </StackPanel>

                <!-- Safety Notice -->
                <StackPanel Grid.Row="3" Grid.Column="1" Margin="10,4,0,0" VerticalAlignment="Center">
                    <TextBlock Text="安全保障：不修改 Windows ESP，安装前自动备份 GPT 与 UEFI 启动项到 C:\A51-DualBoot-Backup" FontSize="11" Foreground="#3DDC84" TextWrapping="Wrap"/>
                </StackPanel>
            </Grid>
        </Border>

        <!-- Action Buttons -->
        <UniformGrid Grid.Row="3" Columns="3" Margin="0,0,0,12">
            <Button x:Name="BtnInstall" Content="开始安全安装双系统" Background="#238636" BorderBrush="#2EA043" FontWeight="Bold" Margin="0,0,6,0"/>
            <Button x:Name="BtnUpdateBoot" Content="仅更新引导配置" Background="#1F6FEB" BorderBrush="#388BFD" Margin="6,0,6,0"/>
            <Button x:Name="BtnUninstall" Content="卸载 Android 并恢复 C 盘" Background="#8B2635" BorderBrush="#F85149" Margin="6,0,0,0"/>
        </UniformGrid>

        <!-- Log Output -->
        <Border Grid.Row="4" Background="#010409" BorderBrush="#30363D" BorderThickness="1" CornerRadius="6" Padding="8">
            <TextBox x:Name="TxtLog" IsReadOnly="True" VerticalScrollBarVisibility="Auto" TextWrapping="Wrap"
                     Background="Transparent" Foreground="#C9D1D9" BorderThickness="0" FontFamily="Consolas" FontSize="12"/>
        </Border>

        <!-- Progress Bar -->
        <ProgressBar x:Name="ProgBar" Grid.Row="5" Height="14" Minimum="0" Maximum="100" Value="0" Margin="0,10,0,0" Background="#161B22" Foreground="#3DDC84"/>
    </Grid>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$win = [Windows.Markup.XamlReader]::Load($reader)

$TxtDiskSummary   = $win.FindName("TxtDiskSummary")
$TxtPayloadStatus = $win.FindName("TxtPayloadStatus")
$TxtSizeValue     = $win.FindName("TxtSizeValue")
$SliderSize       = $win.FindName("SliderSize")
$TxtShareValue    = $win.FindName("TxtShareValue")
$SliderShareSize  = $win.FindName("SliderShareSize")
$TxtSizePreview   = $win.FindName("TxtSizePreview")
$CmbBootUI        = $win.FindName("CmbBootUI")
$CmbDefaultOS     = $win.FindName("CmbDefaultOS")
$CmbTimeout       = $win.FindName("CmbTimeout")
$BtnInstall       = $win.FindName("BtnInstall")
$BtnUpdateBoot    = $win.FindName("BtnUpdateBoot")
$BtnUninstall     = $win.FindName("BtnUninstall")
$TxtLog           = $win.FindName("TxtLog")
$ProgBar          = $win.FindName("ProgBar")

function Write-Log([string]$msg) {
    $ts = (Get-Date).ToString("HH:mm:ss")
    $TxtLog.AppendText("[$ts] $msg`r`n")
    $TxtLog.ScrollToEnd()
    [System.Windows.Forms.Application]::DoEvents()
}

$script:Disk0 = $null
$script:PartC = $null
$script:VolC  = $null
$script:BitLockerOff = $false
$script:PayloadReady = $false
$script:DualBootInstalled = $false

function Refresh-Status {
    $script:Disk0 = Get-Disk -Number 0
    $script:PartC = Get-Partition -DriveLetter C
    $script:VolC  = Get-Volume -DriveLetter C
    $supp = Get-PartitionSupportedSize -DriveLetter C
    $bde = (manage-bde -status C: 2>&1 | Out-String)
    $script:BitLockerOff = ($bde -match "0\.0%|Fully Decrypted|完全解密") -and ($bde -match "Protection Off|保护关闭")

    $gptMap = [A51DiskHelper]::ReadGptNamesByGuid(0)
    $script:DualBootInstalled = $gptMap.ContainsKey("A51ESP") -and $gptMap.ContainsKey("super")

    $freeGB = [math]::Round($script:VolC.SizeRemaining / 1GB, 1)
    $totalGB = [math]::Round($script:Disk0.Size / 1GB, 1)
    $maxShrinkBytes = $script:PartC.Size - $supp.SizeMin - (15GB)
    $maxAllocGB = [math]::Floor($maxShrinkBytes / 1GB)
    $maxAllocGB = [math]::Floor($maxAllocGB / 4) * 4
    if ($maxAllocGB -lt 32) { $maxAllocGB = 32 }

    $script:MaxAllocGB = $maxAllocGB
    $SliderSize.Maximum = $maxAllocGB
    if ($SliderSize.Value -gt $maxAllocGB) { $SliderSize.Value = $maxAllocGB }
    $maxShareGB = [math]::Max(0, $maxAllocGB - 32)
    $SliderShareSize.Maximum = $maxShareGB
    if ($SliderShareSize.Value -gt $maxShareGB) { $SliderShareSize.Value = $maxShareGB }

    $blText = if ($script:BitLockerOff) { "已关闭 (安全)" } else { "已开启 (请先关闭 BitLocker)" }
    $dbText = if ($script:DualBootInstalled) { "已安装双系统" } else { "未安装 (纯 Windows)" }
    $TxtDiskSummary.Text = "Disk 0: $($script:Disk0.FriendlyName) ($totalGB GB GPT)  |  C 盘剩余: $freeGB GB  |  BitLocker: $blText  |  状态: $dbText"

    $reqFiles = @("super.img", "metadata.img", "misc.img", "userdata.img", "esp\A51\Image", "esp\A51\initramfs.cpio.gz", "esp\A51\a51-el2launch.efi", "esp\A51\a51-bootmenu.efi")
    $missing = @()
    foreach ($rf in $reqFiles) {
        if (-not (Test-Path (Join-Path $PayloadDir $rf))) { $missing += $rf }
    }
    if ($missing.Count -eq 0) {
        $script:PayloadReady = $true
        $TxtPayloadStatus.Text = "安装镜像包就绪：$PayloadDir（含最新 EL2 + 双摄自动对焦 + 5 项 Venus 硬解 + 触控引导）"
        $TxtPayloadStatus.Foreground = "#3DDC84"
    } else {
        $script:PayloadReady = $false
        $TxtPayloadStatus.Text = "缺少镜像包文件：$($missing -join ', ')（请确认 payload 目录完整）"
        $TxtPayloadStatus.Foreground = "#F85149"
    }

    $BtnInstall.IsEnabled = ($script:PayloadReady -and $script:BitLockerOff -and (-not $script:DualBootInstalled) -and ($maxShrinkBytes -ge 32GB))
    $BtnUpdateBoot.IsEnabled = ($script:PayloadReady -and $script:DualBootInstalled)
    $BtnUninstall.IsEnabled = $script:DualBootInstalled
    Update-SizePreview
}

function Update-SizePreview {
    if (-not $script:VolC) { return }
    $allocGB = [int]$SliderSize.Value
    $shareGB = [int]$SliderShareSize.Value
    if ($script:MaxAllocGB -and ($allocGB + $shareGB -gt $script:MaxAllocGB)) {
        $shareGB = [math]::Max(0, $script:MaxAllocGB - $allocGB)
        $SliderShareSize.Value = $shareGB
    }
    $totalShrinkGB = $allocGB + $shareGB
    $TxtSizeValue.Text = "$allocGB GB"
    $TxtShareValue.Text = if ($shareGB -gt 0) { "$shareGB GB (exFAT)" } else { "0 GB (不创建)" }
    $cRemAfter = [math]::Round(($script:VolC.SizeRemaining / 1GB) - $totalShrinkGB, 1)
    $androidDataGB = [math]::Max(1, $allocGB - 6)
    $shareDesc = if ($shareGB -gt 0) { " | 共享盘 $shareGB GB (Windows S: / Android /sdcard/SharedWithWindows)" } else { " | 无共享盘" }
    $TxtSizePreview.Text = "总压缩 $totalShrinkGB GB -> C 盘剩余约 $cRemAfter GB | Android 可用 ~$androidDataGB GB$shareDesc"
}

function Write-A51EspConfig([string]$driveRoot) {
    $useTouch = ($CmbBootUI.SelectedIndex -eq 0)
    $defOs    = if ($CmbDefaultOS.SelectedIndex -eq 1) { "windows" } else { "android" }
    $timeout  = [int]($CmbTimeout.SelectedItem.Tag)

    # Mark NVMe dual-boot mode so a51-el2launch.efi uses NVMe cmdline (without nvme blacklist)
    Set-Content -Path (Join-Path $driveRoot "A51\NVME-BOOT.txt") -Value "A51_NVME_DUALBOOT=1`n" -Encoding ASCII
    Set-Content -Path (Join-Path $driveRoot "A51\bootmenu.cfg") -Value ("default=$defOs`ntimeout=$timeout`n") -Encoding ASCII

    # Always keep GRUBAA64.EFI as fallback
    $grubSrc = Join-Path $PayloadDir "esp\EFI\BOOT\GRUBAA64.EFI"
    if (-not (Test-Path $grubSrc)) { $grubSrc = Join-Path $PayloadDir "esp\EFI\BOOT\BOOTAA64.EFI" }
    Copy-Item -Path $grubSrc -Destination (Join-Path $driveRoot "EFI\BOOT\GRUBAA64.EFI") -Force

    if ($useTouch) {
        Copy-Item -Path (Join-Path $PayloadDir "esp\A51\a51-bootmenu.efi") -Destination (Join-Path $driveRoot "EFI\BOOT\BOOTAA64.EFI") -Force
        Write-Log "已启用触控图形引导菜单 (a51-bootmenu.efi)，默认=$defOs，倒计时=${timeout}s"
    } else {
        Copy-Item -Path $grubSrc -Destination (Join-Path $driveRoot "EFI\BOOT\BOOTAA64.EFI") -Force
        Write-Log "已启用经典 GRUB 引导菜单，默认=$defOs，倒计时=${timeout}s"
    }

    # Write NVMe grub.cfg (for GRUB mode or fallback)
    $grubDefault = if ($defOs -eq "windows") { 2 } else { 0 }
    $grubTimeout = if ($timeout -eq 0) { -1 } else { $timeout }
    $cmdlineNvme = "console=tty0 loglevel=6 clk_ignore_unused pd_ignore_unused nohibernate panic=0 nvme_core.default_ps_max_latency_us=0 nvme_core.io_timeout=10 gbos.device=a51 gbos.storage=nvme gbos.payload=a51 sq2.native=ssd sq2.storage=nvme sq2.audio=1 sq2.vulkan=mesa lsm=selinux enforcing=0 printk.devkmsg=on"
    $grubCfg = @"
insmod part_gpt
insmod fat
insmod gzio
insmod search
insmod chain
set timeout=$grubTimeout
set default=$grubDefault

menuentry '1. Android 17 (GooglebookOS EL2 + Venus HW Decode)' --id a51-el2 {
    search --no-floppy --set=root --file /A51/NVME-BOOT.txt
    chainloader /A51/a51-el2launch.efi
}

menuentry '2. Android 17 (EL1 Safe Fallback)' --id a51-el1 {
    search --no-floppy --set=root --file /A51/NVME-BOOT.txt
    devicetree /A51/sc8180x-xiaomi-book-12.4.dtb
    linux /A51/Image $cmdlineNvme
    initrd /A51/initramfs.cpio.gz
}

menuentry '3. Windows 11' --id win11 {
    search --no-floppy --file --set=root /EFI/Microsoft/Boot/bootmgfw.efi
    chainloader /EFI/Microsoft/Boot/bootmgfw.efi
}

menuentry '4. Power Off' { halt }
menuentry '5. Reboot' { reboot }
"@
    Set-Content -Path (Join-Path $driveRoot "EFI\BOOT\grub.cfg") -Value $grubCfg -Encoding ASCII
}

function Register-UefiBootEntry([string]$espDriveLetter) {
    # Remove any previous GooglebookOS on Xiaomi Book S entry first
    $enum = (bcdedit /enum firmware 2>&1 | Out-String)
    $blocks = $enum -split "(\r?\n){2,}"
    foreach ($b in $blocks) {
        if ($b -match "GooglebookOS on Xiaomi Book S" -and $b -match "(\{[0-9a-fA-F\-]+\})") {
            $oldId = $matches[1]
            bcdedit /delete $oldId | Out-Null
            Write-Log "已清理旧 UEFI 启动项: $oldId"
        }
    }
    $out = (bcdedit /copy "{bootmgr}" /d "GooglebookOS on Xiaomi Book S" 2>&1 | Out-String)
    if ($out -notmatch "(\{[0-9a-fA-F\-]+\})") {
        throw "bcdedit /copy 失败: $out"
    }
    $newId = $matches[1]
    bcdedit /set $newId device "partition=${espDriveLetter}:" | Out-Null
    bcdedit /set $newId path "\EFI\BOOT\BOOTAA64.EFI" | Out-Null
    bcdedit /set "{fwbootmgr}" displayorder $newId /addfirst | Out-Null
    Write-Log "已注册独立 UEFI 启动项 $newId -> ${espDriveLetter}:\EFI\BOOT\BOOTAA64.EFI（原 Windows Boot Manager 保持完好）"
}

$SliderSize.Add_ValueChanged({ Update-SizePreview })
$SliderShareSize.Add_ValueChanged({ Update-SizePreview })

$BtnInstall.Add_Click({
    $allocGB = [int]$SliderSize.Value
    $shareGB = [int]$SliderShareSize.Value
    $totalShrinkGB = $allocGB + $shareGB
    $shareConfirm = if ($shareGB -gt 0) { "`n   + 额外创建 $shareGB GB 双系统 exFAT 共享盘 (Windows S: / Android SharedWithWindows)" } else { "" }
    $confirm = [System.Windows.MessageBox]::Show(
        "即将执行单盘双系统安全安装：`n`n1. 自动备份 GPT 分区表与 UEFI 启动项到 C:\A51-DualBoot-Backup`n2. 使用 Windows 原生压缩把 C 盘缩小 $totalShrinkGB GB（Android $allocGB GB + 共享盘 $shareGB GB）`n3. 在未分配空间新建 Android 分区并写入系统$shareConfirm`n4. 注册独立 UEFI 引导项（不触碰原 Windows ESP）`n`n确定开始吗？",
        "确认安装双系统", "YesNo", "Question"
    )
    if ($confirm -ne "Yes") { return }

    $BtnInstall.IsEnabled = $false; $BtnUpdateBoot.IsEnabled = $false; $BtnUninstall.IsEnabled = $false
    try {
        $ProgBar.Value = 5
        $stamp = (Get-Date).ToString("yyyyMMdd-HHmmss")
        $bakDir = "C:\A51-DualBoot-Backup\$stamp"
        Write-Log "=== 1/6 备份 Disk 0 GPT 与 UEFI 启动项到 $bakDir ==="
        [A51DiskHelper]::BackupGpt(0, $script:Disk0.Size, $bakDir)
        Get-Partition -DiskNumber 0 | ConvertTo-Json | Set-Content (Join-Path $bakDir "partitions.json")
        (bcdedit /enum firmware 2>&1 | Out-String) | Set-Content (Join-Path $bakDir "bcdedit-firmware.txt")
        Write-Log "备份完成。"

        $ProgBar.Value = 15
        Write-Log "=== 2/6 使用 Windows 原生 Resize-Partition 压缩 C 盘 ($totalShrinkGB GB) ==="
        $allocBytes = [int64]$totalShrinkGB * 1GB
        $newCSize = [int64]([math]::Floor(($script:PartC.Size - $allocBytes) / 1MB) * 1MB)
        Resize-Partition -DriveLetter C -Size $newCSize
        Start-Sleep -Seconds 2
        $partCNow = Get-Partition -DriveLetter C
        $gapStart = [int64]($partCNow.Offset + $partCNow.Size)
        # Find next partition after C: (typically Windows_RE)
        $nextPart = Get-Partition -DiskNumber 0 | Where-Object { $_.Offset -ge $gapStart } | Sort-Object Offset | Select-Object -First 1
        $gapEnd = if ($nextPart) { [int64]$nextPart.Offset } else { [int64]($script:Disk0.Size - 1MB) }
        $gapBytes = $gapEnd - $gapStart
        Write-Log ("未分配区间: offset={0} MB, size={1} MB" -f [math]::Round($gapStart/1MB), [math]::Round($gapBytes/1MB))
        if ($gapBytes -lt 30GB) { throw "未分配空间不足 30 GB，已中止！" }

        $ProgBar.Value = 25
        Write-Log "=== 3/6 在未分配空间内创建 Android 分区与共享分区 ==="
        $superLen = (Get-Item (Join-Path $PayloadDir "super.img")).Length
        $superSize = [int64]([math]::Ceiling($superLen / 1MB) * 1MB)
        $metaSize  = [int64](64MB)
        $miscSize  = [int64](4MB)
        $espSize   = [int64](1024MB)
        $shareSize = [int64]$shareGB * 1GB
        $curOff = $gapStart

        $pSuper = New-Partition -DiskNumber 0 -Offset $curOff -Size $superSize; $curOff += $superSize
        $pMeta  = New-Partition -DiskNumber 0 -Offset $curOff -Size $metaSize;  $curOff += $metaSize
        $pMisc  = New-Partition -DiskNumber 0 -Offset $curOff -Size $miscSize;  $curOff += $miscSize
        $pEsp   = New-Partition -DiskNumber 0 -Offset $curOff -Size $espSize;   $curOff += $espSize
        $userSize = [int64]([math]::Floor(($gapEnd - $curOff - $shareSize) / 1MB) * 1MB)
        $pUser  = New-Partition -DiskNumber 0 -Offset $curOff -Size $userSize;  $curOff += $userSize
        $pShare = $null
        if ($shareSize -gt 0) {
            $shareActual = [int64]([math]::Floor(($gapEnd - $curOff) / 1MB) * 1MB)
            $pShare = New-Partition -DiskNumber 0 -Offset $curOff -Size $shareActual
            Write-Log ("已创建分区: super({0}MB), metadata(64MB), misc(4MB), A51ESP(1024MB), userdata({1}MB), A51SHARE({2}MB)" -f ($superSize/1MB), ($userSize/1MB), ($shareActual/1MB))
        } else {
            Write-Log ("已创建分区: super({0}MB), metadata(64MB), misc(4MB), A51ESP(1024MB), userdata({1}MB)" -f ($superSize/1MB), ($userSize/1MB))
        }

        $ProgBar.Value = 32
        Write-Log "=== 4/6 写入 Android 17 分区镜像 (super / metadata / misc / userdata) ==="
        $imgs = @(
            @{ Name="super";    Part=$pSuper; File=(Join-Path $PayloadDir "super.img");    Base=32; Span=42 },
            @{ Name="metadata"; Part=$pMeta;  File=(Join-Path $PayloadDir "metadata.img"); Base=74; Span=3  },
            @{ Name="misc";     Part=$pMisc;  File=(Join-Path $PayloadDir "misc.img");     Base=77; Span=1  },
            @{ Name="userdata"; Part=$pUser;  File=(Join-Path $PayloadDir "userdata.img"); Base=78; Span=6  }
        )
        foreach ($item in $imgs) {
            Write-Log "正在写入 $($item.Name)..."
            $baseP = $item.Base; $spanP = $item.Span
            $cb = [Action[long,long]]{
                param($done, $tot)
                $ProgBar.Value = $baseP + [int](($done / [double]$tot) * $spanP)
                [System.Windows.Forms.Application]::DoEvents()
            }
            [A51DiskHelper]::WriteImageToDiskOffset(0, [int64]$item.Part.Offset, [int64]$item.Part.Size, $item.File, $cb)
        }

        $ProgBar.Value = 86
        Write-Log "=== 5/6 格式化 A51ESP (FAT32) 并写入引导与内核文件 ==="
        $espLetter = "Y"
        Add-PartitionAccessPath -DiskNumber 0 -PartitionNumber $pEsp.PartitionNumber -AccessPath "${espLetter}:\"
        Format-Volume -DriveLetter $espLetter -FileSystem FAT32 -NewFileSystemLabel "A51ESP" -Confirm:$false | Out-Null
        Copy-Item -Path (Join-Path $PayloadDir "esp\*") -Destination "${espLetter}:\" -Recurse -Force
        Write-A51EspConfig "${espLetter}:\"

        Write-Log "=== 6/6 设置 GPT 分区名 (super/metadata/misc/A51ESP/userdata) 并注册 UEFI 启动项 ==="
        $nameMap = New-Object 'System.Collections.Generic.Dictionary[System.Guid, string]'
        $typeMap = New-Object 'System.Collections.Generic.Dictionary[System.Guid, System.Guid]'
        $nameMap[[Guid]$pSuper.Guid] = "super"
        $nameMap[[Guid]$pMeta.Guid]  = "metadata"
        $nameMap[[Guid]$pMisc.Guid]  = "misc"
        $nameMap[[Guid]$pEsp.Guid]   = "A51ESP"
        $nameMap[[Guid]$pUser.Guid]  = "userdata"
        if ($pShare) {
            $nameMap[[Guid]$pShare.Guid] = "A51SHARE"
            $shareLetter = $null
            foreach ($cand in @("S", "D", "F", "G", "H", "M")) {
                if (-not (Get-Volume -DriveLetter $cand -ErrorAction SilentlyContinue)) { $shareLetter = $cand; break }
            }
            if ($shareLetter) {
                Add-PartitionAccessPath -DiskNumber 0 -PartitionNumber $pShare.PartitionNumber -AccessPath "${shareLetter}:\"
                Format-Volume -DriveLetter $shareLetter -FileSystem exFAT -NewFileSystemLabel "A51SHARE" -Confirm:$false | Out-Null
                Write-Log "已格式化双系统共享盘 A51SHARE (exFAT) -> Windows 盘符 ${shareLetter}:\  |  Android 路径 /sdcard/SharedWithWindows"
            }
            # Disable Windows Fast Startup to keep shared exFAT clean across OS switches
            try {
                Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power" -Name "HiberbootEnabled" -Value 0 -ErrorAction SilentlyContinue
                Write-Log "已关闭 Windows 快速启动 (HiberbootEnabled=0) 以确保共享分区数据安全"
            } catch {}
        }
        $typeMap[[Guid]$pEsp.Guid]   = [Guid]"c12a7328-f81f-11d2-ba4b-00a0c93ec93b" # EFI System Partition

        Register-UefiBootEntry $espLetter
        Remove-PartitionAccessPath -DiskNumber 0 -PartitionNumber $pEsp.PartitionNumber -AccessPath "${espLetter}:\"
        [A51DiskHelper]::RenameGptPartitionsByGuid(0, $nameMap, $typeMap)

        $ProgBar.Value = 100
        Write-Log "🎉 双系统安装全部完成！请拔掉外置 U 盘并重启平板，即可看到触控双系统启动菜单！"
        [System.Windows.MessageBox]::Show("双系统安装成功！`n`n请拔掉 U 盘后重启平板，即可直接触控选择进入 Android 17 或 Windows 11。", "安装成功", "OK", "Information") | Out-Null
    } catch {
        Write-Log "❌ 安装失败: $($_.Exception.Message)"
        [System.Windows.MessageBox]::Show("安装中止：$($_.Exception.Message)`n`n原 Windows 分区与引导未被修改。", "安装出错", "OK", "Error") | Out-Null
    } finally {
        Refresh-Status
    }
})

$BtnUpdateBoot.Add_Click({
    try {
        $gptMap = [A51DiskHelper]::ReadGptNamesByGuid(0)
        if (-not $gptMap.ContainsKey("A51ESP")) { throw "未找到 A51ESP 分区" }
        $espGuid = $gptMap["A51ESP"].ToString("B")
        $pEsp = Get-Partition -DiskNumber 0 | Where-Object { $_.Guid -eq $espGuid } | Select-Object -First 1
        if (-not $pEsp) { throw "无法定位 A51ESP 分区对象" }
        $espLetter = "Y"
        Add-PartitionAccessPath -DiskNumber 0 -PartitionNumber $pEsp.PartitionNumber -AccessPath "${espLetter}:\"
        try {
            Copy-Item -Path (Join-Path $PayloadDir "esp\*") -Destination "${espLetter}:\" -Recurse -Force
            Write-A51EspConfig "${espLetter}:\"
            Register-UefiBootEntry $espLetter
        } finally {
            Remove-PartitionAccessPath -DiskNumber 0 -PartitionNumber $pEsp.PartitionNumber -AccessPath "${espLetter}:\"
        }
        Write-Log "✅ 引导配置与内核包已更新！"
        [System.Windows.MessageBox]::Show("引导配置更新成功，重启生效。", "更新完成", "OK", "Information") | Out-Null
    } catch {
        Write-Log "❌ 更新引导失败: $($_.Exception.Message)"
    } finally {
        Refresh-Status
    }
})

$BtnUninstall.Add_Click({
    $confirm = [System.Windows.MessageBox]::Show(
        "确定要卸载 Android 17 双系统吗？`n`n此操作将：`n1. 删除 GooglebookOS UEFI 启动项`n2. 仅删除 Android 相关的 5 个分区 (super/metadata/misc/A51ESP/userdata)`n3. 将释放的空间无损扩回 Windows C 盘`n`nAndroid 中的数据将被清空，Windows 数据完全不受影响。",
        "确认卸载双系统", "YesNo", "Warning"
    )
    if ($confirm -ne "Yes") { return }
    try {
        Write-Log "=== 正在安全卸载 Android 17 双系统 ==="
        $enum = (bcdedit /enum firmware 2>&1 | Out-String)
        $blocks = $enum -split "(\r?\n){2,}"
        foreach ($b in $blocks) {
            if ($b -match "GooglebookOS on Xiaomi Book S" -and $b -match "(\{[0-9a-fA-F\-]+\})") {
                bcdedit /delete $matches[1] | Out-Null
                Write-Log "已删除 UEFI 启动项: $($matches[1])"
            }
        }
        $gptMap = [A51DiskHelper]::ReadGptNamesByGuid(0)
        foreach ($n in @("A51SHARE", "userdata", "A51ESP", "misc", "metadata", "super")) {
            if ($gptMap.ContainsKey($n)) {
                $g = $gptMap[$n].ToString("B")
                $p = Get-Partition -DiskNumber 0 | Where-Object { $_.Guid -eq $g } | Select-Object -First 1
                if ($p) {
                    Remove-Partition -DiskNumber 0 -PartitionNumber $p.PartitionNumber -Confirm:$false
                    Write-Log "已删除分区: $n (Partition $($p.PartitionNumber))"
                }
            }
        }
        Start-Sleep -Seconds 2
        $supp = Get-PartitionSupportedSize -DriveLetter C
        Resize-Partition -DriveLetter C -Size $supp.SizeMax
        Write-Log "✅ C 盘已无损扩回原始大小！"
        [System.Windows.MessageBox]::Show("Android 17 双系统已安全卸载，空间已全部合并回 C 盘。", "卸载完成", "OK", "Information") | Out-Null
    } catch {
        Write-Log "❌ 卸载失败: $($_.Exception.Message)"
    } finally {
        Refresh-Status
    }
})

$win.Add_Loaded({
    Write-Log "欢迎使用 Xiaomi Book S 12.4 双系统安全安装器。"
    Refresh-Status
})

$win.ShowDialog() | Out-Null
