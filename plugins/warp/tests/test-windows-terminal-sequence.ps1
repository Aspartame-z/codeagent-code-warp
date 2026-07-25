param(
    [Parameter(Mandatory = $true)]
    [string] $HelperPath
)

$ErrorActionPreference = 'Stop'

try {
    $helperSource = Get-Content -Raw -LiteralPath $HelperPath
    $nativeSourceMatch = [regex]::Match(
        $helperSource,
        "(?s)\`$nativeMethods = @'\r?\n(.*?)\r?\n'@")
    if (-not $nativeSourceMatch.Success) {
        exit 1
    }

    $testSource = @'
public static class WarpConsolePartialWriteTests
{
    public static bool Run()
    {
        return WritesRemainingBytesOnTheSameHandle() &&
            ReportsPartialProgressWithoutRetryingTheFrame() &&
            ReportsZeroProgressSeparately();
    }

    private static bool WritesRemainingBytesOnTheSameHandle()
    {
        int calls = 0;
        bool wroteAnyBytes;
        byte[] sequence = new byte[] { 1, 2, 3, 4 };
        bool result = WarpConsoleNativeMethods.WriteAllBytes(
            IntPtr.Zero,
            sequence,
            delegate(IntPtr handle, byte[] buffer, uint length, out uint written, IntPtr overlapped)
            {
                calls++;
                if (calls == 1 && Matches(buffer, new byte[] { 1, 2, 3, 4 }))
                {
                    written = 2;
                    return true;
                }
                if (calls == 2 && Matches(buffer, new byte[] { 3, 4 }))
                {
                    written = 2;
                    return true;
                }
                written = 0;
                return false;
            },
            out wroteAnyBytes);
        return result && wroteAnyBytes && calls == 2;
    }

    private static bool ReportsPartialProgressWithoutRetryingTheFrame()
    {
        int calls = 0;
        bool wroteAnyBytes;
        bool result = WarpConsoleNativeMethods.WriteAllBytes(
            IntPtr.Zero,
            new byte[] { 1, 2, 3 },
            delegate(IntPtr handle, byte[] buffer, uint length, out uint written, IntPtr overlapped)
            {
                calls++;
                written = calls == 1 ? 1U : 0U;
                return calls == 1;
            },
            out wroteAnyBytes);
        return !result && wroteAnyBytes && calls == 2;
    }

    private static bool ReportsZeroProgressSeparately()
    {
        int calls = 0;
        bool wroteAnyBytes;
        bool result = WarpConsoleNativeMethods.WriteAllBytes(
            IntPtr.Zero,
            new byte[] { 1, 2 },
            delegate(IntPtr handle, byte[] buffer, uint length, out uint written, IntPtr overlapped)
            {
                calls++;
                written = 0;
                return true;
            },
            out wroteAnyBytes);
        return !result && !wroteAnyBytes && calls == 1;
    }

    private static bool Matches(byte[] actual, byte[] expected)
    {
        if (actual.Length != expected.Length)
        {
            return false;
        }
        for (int i = 0; i < actual.Length; i++)
        {
            if (actual[i] != expected[i])
            {
                return false;
            }
        }
        return true;
    }
}
'@

    $combinedSource = $nativeSourceMatch.Groups[1].Value + "`r`n" + $testSource
    Add-Type -TypeDefinition $combinedSource -Language CSharp -ErrorAction Stop
    if (-not [WarpConsolePartialWriteTests]::Run()) {
        exit 1
    }
} catch {
    if ($env:WARP_TEST_WINDOWS_DEBUG -eq '1') {
        Write-Error $_
    }
    exit 1
}

exit 0
