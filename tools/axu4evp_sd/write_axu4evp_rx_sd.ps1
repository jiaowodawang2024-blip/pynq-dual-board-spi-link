param(
    [int]$DiskNumber = 1,
    [string]$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path,
    [string]$RootfsImage = "\\wsl.localhost\Ubuntu-24.04\tmp\axu4evp_rx_rootfs.ext4"
)

$ErrorActionPreference = "Stop"

$BootSrc = Join-Path $RepoRoot "artifacts\rx\axu4evp\boot\BOOT_rx_dual_dma_axu4evp.BIN"
$ImageUbSrc = Join-Path $RepoRoot "artifacts\rx\axu4evp\boot\image.ub"
$BootScrSrc = Join-Path $RepoRoot "artifacts\rx\axu4evp\boot\boot.scr"
$PhysicalDrive = "\\.\PHYSICALDRIVE$DiskNumber"

function Assert-SafeDisk {
    param([int]$Number)
    $disk = Get-Disk -Number $Number
    if ($disk.BusType -ne "USB" -or $disk.Size -lt 30000000000 -or $disk.Size -gt 33000000000) {
        throw "Disk $Number safety check failed: BusType=$($disk.BusType) Size=$($disk.Size)"
    }
    return $disk
}

function File-Sha256 {
    param([string]$Path)
    return (Get-FileHash -Algorithm SHA256 $Path).Hash.ToLower()
}

function Partition-Sha256 {
    param(
        [string]$PhysicalDrive,
        [int64]$Offset,
        [int64]$Length
    )
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $stream = [System.IO.File]::Open($PhysicalDrive, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
        [void]$stream.Seek($Offset, [System.IO.SeekOrigin]::Begin)
        $buffer = New-Object byte[] (4 * 1024 * 1024)
        $remaining = $Length
        while ($remaining -gt 0) {
            $want = [int][Math]::Min([int64]$buffer.Length, $remaining)
            $read = $stream.Read($buffer, 0, $want)
            if ($read -le 0) {
                throw "Unexpected EOF while hashing partition"
            }
            [void]$sha.TransformBlock($buffer, 0, $read, $null, 0)
            $remaining -= $read
        }
        [void]$sha.TransformFinalBlock([byte[]]::new(0), 0, 0)
        return (($sha.Hash | ForEach-Object { "{0:x2}" -f $_ }) -join "")
    }
    finally {
        $stream.Dispose()
        $sha.Dispose()
    }
}

$disk = Assert-SafeDisk $DiskNumber
$part1 = Get-Partition -DiskNumber $DiskNumber -PartitionNumber 1
$part2 = Get-Partition -DiskNumber $DiskNumber -PartitionNumber 2
if ($part1.DriveLetter -ne "F") {
    throw "Expected SD FAT partition to be mounted as F:, got '$($part1.DriveLetter)'"
}

Write-Host "Using disk ${DiskNumber}: $($disk.FriendlyName), size=$($disk.Size)"
Write-Host "Partition 1: drive=F: size=$($part1.Size) offset=$($part1.Offset)"
Write-Host "Partition 2: size=$($part2.Size) offset=$($part2.Offset)"

Repair-Volume -DriveLetter F -OfflineScanAndFix | Out-Null

$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
foreach ($name in @("BOOT.BIN", "image.ub", "boot.scr", "autostart.sh")) {
    $path = "F:\$name"
    if (Test-Path $path) {
        if ($name -eq "autostart.sh") {
            Remove-Item -Force $path
            Write-Host "Removed stale $path"
        } else {
            Rename-Item -Force $path "$name.bak_$stamp"
        }
    }
}

Copy-Item -Force $BootSrc "F:\BOOT.BIN"
Copy-Item -Force $ImageUbSrc "F:\image.ub"
Copy-Item -Force $BootScrSrc "F:\boot.scr"

$bootSrcHash = File-Sha256 $BootSrc
$bootDstHash = File-Sha256 "F:\BOOT.BIN"
$imageSrcHash = File-Sha256 $ImageUbSrc
$imageDstHash = File-Sha256 "F:\image.ub"
$bootScrSrcHash = File-Sha256 $BootScrSrc
$bootScrDstHash = File-Sha256 "F:\boot.scr"
Write-Host "BOOT.BIN src=$bootSrcHash dst=$bootDstHash"
Write-Host "image.ub src=$imageSrcHash dst=$imageDstHash"
Write-Host "boot.scr src=$bootScrSrcHash dst=$bootScrDstHash"
if ($bootSrcHash -ne $bootDstHash) { throw "BOOT.BIN hash mismatch" }
if ($imageSrcHash -ne $imageDstHash) { throw "image.ub hash mismatch" }
if ($bootScrSrcHash -ne $bootScrDstHash) { throw "boot.scr hash mismatch" }

$rootfs = Get-Item $RootfsImage
if ($rootfs.Length -gt $part2.Size) {
    throw "Rootfs image is larger than partition 2: image=$($rootfs.Length) partition=$($part2.Size)"
}

Write-Host "Writing rootfs image $RootfsImage to $PhysicalDrive partition 2"
$inputStream = [System.IO.File]::Open($RootfsImage, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
$outputStream = [System.IO.File]::Open($PhysicalDrive, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::ReadWrite)
try {
    [void]$outputStream.Seek($part2.Offset, [System.IO.SeekOrigin]::Begin)
    $buffer = New-Object byte[] (4 * 1024 * 1024)
    $total = [int64]0
    while (($read = $inputStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
        $outputStream.Write($buffer, 0, $read)
        $total += $read
        if (($total % (256MB)) -lt $read) {
            $pct = [int](($total * 100) / $rootfs.Length)
            Write-Host "$pct% $total/$($rootfs.Length)"
        }
    }
    $outputStream.Flush($true)
    Write-Host "ROOTFS_WRITE_OK bytes=$total"
}
finally {
    $outputStream.Dispose()
    $inputStream.Dispose()
}

$rootfsHash = File-Sha256 $RootfsImage
$partHash = Partition-Sha256 $PhysicalDrive $part2.Offset $rootfs.Length
Write-Host "rootfs src=$rootfsHash"
Write-Host "rootfs dst=$partHash"
if ($rootfsHash -ne $partHash) {
    throw "rootfs partition hash mismatch"
}

Write-Host "AXU4EVP_RX_SD_WRITE_VERIFY_OK"
