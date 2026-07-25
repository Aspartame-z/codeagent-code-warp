param(
    [Parameter(Mandatory = $true)]
    [string] $SequenceBase64
)

$nativeMethods = @'
using System;
using System.Runtime.InteropServices;

public static class WarpConsoleNativeMethods
{
    public const uint GenericWrite = 0x40000000;
    public const uint FileShareRead = 0x00000001;
    public const uint FileShareWrite = 0x00000002;
    public const uint OpenExisting = 3;

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool FreeConsole();

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool AttachConsole(uint processId);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern IntPtr CreateFile(
        string fileName,
        uint desiredAccess,
        uint shareMode,
        IntPtr securityAttributes,
        uint creationDisposition,
        uint flagsAndAttributes,
        IntPtr templateFile);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool WriteFile(
        IntPtr file,
        byte[] buffer,
        uint bytesToWrite,
        out uint bytesWritten,
        IntPtr overlapped);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool CloseHandle(IntPtr handle);
}
'@

try {
    Add-Type -TypeDefinition $nativeMethods -ErrorAction Stop | Out-Null
    $sequenceBytes = [Convert]::FromBase64String($SequenceBase64)
} catch {
    exit 1
}

if ($sequenceBytes.Length -eq 0) {
    exit 1
}

$ancestorPids = New-Object System.Collections.Generic.List[uint32]
$seenPids = @{}
$currentPid = [uint32] $PID
$seenPids[$currentPid] = $true

for ($depth = 0; $depth -lt 32; $depth++) {
    try {
        $process = Get-CimInstance Win32_Process -Filter "ProcessId = $currentPid" -ErrorAction Stop
    } catch {
        break
    }

    if ($null -eq $process) {
        break
    }

    $parentPid = [uint32] $process.ParentProcessId
    if ($parentPid -eq 0 -or $seenPids.ContainsKey($parentPid)) {
        break
    }

    $ancestorPids.Add($parentPid)
    $seenPids[$parentPid] = $true
    $currentPid = $parentPid
}

$invalidHandle = [IntPtr]::new(-1)

foreach ($ancestorPid in $ancestorPids) {
    [WarpConsoleNativeMethods]::FreeConsole() | Out-Null
    if (-not [WarpConsoleNativeMethods]::AttachConsole($ancestorPid)) {
        continue
    }

    $consoleHandle = [IntPtr]::Zero
    $wroteAllBytes = $false
    try {
        $consoleHandle = [WarpConsoleNativeMethods]::CreateFile(
            'CONOUT$',
            [WarpConsoleNativeMethods]::GenericWrite,
            [WarpConsoleNativeMethods]::FileShareRead -bor [WarpConsoleNativeMethods]::FileShareWrite,
            [IntPtr]::Zero,
            [WarpConsoleNativeMethods]::OpenExisting,
            0,
            [IntPtr]::Zero)

        if ($consoleHandle -ne [IntPtr]::Zero -and $consoleHandle -ne $invalidHandle) {
            [uint32] $bytesWritten = 0
            $writeSucceeded = [WarpConsoleNativeMethods]::WriteFile(
                $consoleHandle,
                $sequenceBytes,
                [uint32] $sequenceBytes.Length,
                [ref] $bytesWritten,
                [IntPtr]::Zero)
            $wroteAllBytes = $writeSucceeded -and $bytesWritten -eq $sequenceBytes.Length
        }
    } finally {
        if ($consoleHandle -ne [IntPtr]::Zero -and $consoleHandle -ne $invalidHandle) {
            [WarpConsoleNativeMethods]::CloseHandle($consoleHandle) | Out-Null
        }
        [WarpConsoleNativeMethods]::FreeConsole() | Out-Null
    }

    if ($wroteAllBytes) {
        exit 0
    }
}

exit 1
