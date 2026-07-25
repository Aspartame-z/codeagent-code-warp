param(
    [Parameter(Mandatory = $true)]
    [string] $SequenceBase64
)

$nativeMethods = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class WarpConsoleNativeMethods
{
    private const uint SnapshotProcess = 0x00000002;
    private const uint GenericWrite = 0x40000000;
    private const uint FileShareRead = 0x00000001;
    private const uint FileShareWrite = 0x00000002;
    private const uint OpenExisting = 3;
    private static readonly IntPtr InvalidHandleValue = new IntPtr(-1);

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct ProcessEntry32
    {
        public uint Size;
        public uint UsageCount;
        public uint ProcessId;
        public IntPtr DefaultHeapId;
        public uint ModuleId;
        public uint ThreadCount;
        public uint ParentProcessId;
        public int BasePriority;
        public uint Flags;

        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)]
        public string ExecutableFile;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr CreateToolhelp32Snapshot(uint flags, uint processId);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool Process32FirstW(IntPtr snapshot, ref ProcessEntry32 entry);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool Process32NextW(IntPtr snapshot, ref ProcessEntry32 entry);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool FreeConsole();

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool AttachConsole(uint processId);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr CreateFile(
        string fileName,
        uint desiredAccess,
        uint shareMode,
        IntPtr securityAttributes,
        uint creationDisposition,
        uint flagsAndAttributes,
        IntPtr templateFile);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool WriteFile(
        IntPtr file,
        byte[] buffer,
        uint bytesToWrite,
        out uint bytesWritten,
        IntPtr overlapped);

    public delegate bool WriteFileDelegate(
        IntPtr file,
        byte[] buffer,
        uint bytesToWrite,
        out uint bytesWritten,
        IntPtr overlapped);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr handle);

    private static uint[] GetAncestorProcessIds(uint startingProcessId, int maxDepth)
    {
        var parents = new Dictionary<uint, uint>();
        IntPtr snapshot = CreateToolhelp32Snapshot(SnapshotProcess, 0);
        if (snapshot == InvalidHandleValue)
        {
            return new uint[0];
        }

        try
        {
            var entry = new ProcessEntry32();
            entry.Size = (uint)Marshal.SizeOf(typeof(ProcessEntry32));
            if (Process32FirstW(snapshot, ref entry))
            {
                do
                {
                    parents[entry.ProcessId] = entry.ParentProcessId;
                    entry.Size = (uint)Marshal.SizeOf(typeof(ProcessEntry32));
                }
                while (Process32NextW(snapshot, ref entry));
            }
        }
        finally
        {
            CloseHandle(snapshot);
        }

        var ancestors = new List<uint>();
        var seen = new HashSet<uint>();
        uint currentProcessId = startingProcessId;
        seen.Add(currentProcessId);

        for (int depth = 0; depth < maxDepth; depth++)
        {
            uint parentProcessId;
            if (!parents.TryGetValue(currentProcessId, out parentProcessId) ||
                parentProcessId == 0 ||
                !seen.Add(parentProcessId))
            {
                break;
            }

            ancestors.Add(parentProcessId);
            currentProcessId = parentProcessId;
        }

        return ancestors.ToArray();
    }

    public static bool WriteAllBytes(
        IntPtr consoleHandle,
        byte[] sequenceBytes,
        WriteFileDelegate writer,
        out bool wroteAnyBytes)
    {
        wroteAnyBytes = false;
        int offset = 0;

        while (offset < sequenceBytes.Length)
        {
            byte[] remainingBytes;
            if (offset == 0)
            {
                remainingBytes = sequenceBytes;
            }
            else
            {
                remainingBytes = new byte[sequenceBytes.Length - offset];
                Buffer.BlockCopy(
                    sequenceBytes,
                    offset,
                    remainingBytes,
                    0,
                    remainingBytes.Length);
            }

            uint bytesWritten;
            bool writeSucceeded = writer(
                consoleHandle,
                remainingBytes,
                (uint)remainingBytes.Length,
                out bytesWritten,
                IntPtr.Zero);

            if (bytesWritten > 0)
            {
                wroteAnyBytes = true;
            }
            if (bytesWritten > remainingBytes.Length)
            {
                return false;
            }

            offset += (int)bytesWritten;
            if (!writeSucceeded || bytesWritten == 0)
            {
                return false;
            }
        }

        return true;
    }

    public static bool TryWriteToAncestorConsole(
        uint startingProcessId,
        byte[] sequenceBytes,
        int maxDepth)
    {
        foreach (uint ancestorProcessId in GetAncestorProcessIds(startingProcessId, maxDepth))
        {
            FreeConsole();
            if (!AttachConsole(ancestorProcessId))
            {
                continue;
            }

            IntPtr consoleHandle = IntPtr.Zero;
            bool wroteAllBytes = false;
            bool wroteAnyBytes = false;
            try
            {
                consoleHandle = CreateFile(
                    "CONOUT$",
                    GenericWrite,
                    FileShareRead | FileShareWrite,
                    IntPtr.Zero,
                    OpenExisting,
                    0,
                    IntPtr.Zero);

                if (consoleHandle != IntPtr.Zero && consoleHandle != InvalidHandleValue)
                {
                    wroteAllBytes = WriteAllBytes(
                        consoleHandle,
                        sequenceBytes,
                        WriteFile,
                        out wroteAnyBytes);
                }
            }
            finally
            {
                if (consoleHandle != IntPtr.Zero && consoleHandle != InvalidHandleValue)
                {
                    CloseHandle(consoleHandle);
                }
                FreeConsole();
            }

            if (wroteAllBytes)
            {
                return true;
            }
            if (wroteAnyBytes)
            {
                return false;
            }
        }

        return false;
    }
}
'@

try {
    $sequenceBytes = [Convert]::FromBase64String($SequenceBase64)
} catch {
    exit 1
}

if ($sequenceBytes.Length -eq 0) {
    exit 1
}

try {
    Add-Type -TypeDefinition $nativeMethods -Language CSharp -ErrorAction Stop
} catch {
    exit 1
}

try {
    $wroteSequence = [WarpConsoleNativeMethods]::TryWriteToAncestorConsole(
        [uint32] $PID,
        $sequenceBytes,
        32)
} catch {
    exit 1
}

if ($wroteSequence) {
    exit 0
}

exit 1
