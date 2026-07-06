$ErrorActionPreference = "Stop"

$DiskNumber = 2
$ImagePath = "\\wsl.localhost\Ubuntu-24.04\tmp\axu4evp_rootfs.ext4"
$PhysicalDrive = "\\.\PHYSICALDRIVE$DiskNumber"

$disk = Get-Disk -Number $DiskNumber
if ($disk.BusType -ne "USB" -or $disk.Size -lt 30000000000 -or $disk.Size -gt 33000000000) {
    throw "Disk $DiskNumber safety check failed: BusType=$($disk.BusType) Size=$($disk.Size)"
}

$part = Get-Partition -DiskNumber $DiskNumber -PartitionNumber 2
$image = Get-Item $ImagePath
if ($image.Length -gt $part.Size) {
    throw "Image is larger than partition 2: image=$($image.Length) partition=$($part.Size)"
}

Write-Host "Writing $ImagePath to $PhysicalDrive partition 2"
Write-Host "Offset=$($part.Offset) Bytes=$($image.Length)"

$inputStream = $null
$outputStream = $null
try {
    $inputStream = [System.IO.File]::Open($ImagePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
    $outputStream = [System.IO.File]::Open($PhysicalDrive, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::ReadWrite)
    [void]$outputStream.Seek($part.Offset, [System.IO.SeekOrigin]::Begin)

    $buffer = New-Object byte[] (4 * 1024 * 1024)
    $total = 0L
    while (($read = $inputStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
        $outputStream.Write($buffer, 0, $read)
        $total += $read
        if (($total % (256MB)) -lt $buffer.Length) {
            $pct = [int](($total * 100) / $image.Length)
            Write-Host ("{0}% {1}/{2} bytes" -f $pct, $total, $image.Length)
        }
    }
    $outputStream.Flush($true)
    Write-Host "Write complete: $total bytes"
}
finally {
    if ($outputStream) { $outputStream.Dispose() }
    if ($inputStream) { $inputStream.Dispose() }
}

Get-Partition -DiskNumber $DiskNumber | Format-Table PartitionNumber,DriveLetter,MbrType,Size,Offset -Auto
