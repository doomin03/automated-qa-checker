param([Parameter(Mandatory=$true, Position=0)][int]$OwnerProcessId)
$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

public static class OwnedProcessJob {
    [StructLayout(LayoutKind.Sequential)]
    private struct BasicLimits {
        public long ProcessTime, JobTime;
        public uint LimitFlags;
        public UIntPtr MinimumWorkingSet, MaximumWorkingSet;
        public uint ActiveProcessLimit;
        public UIntPtr Affinity;
        public uint PriorityClass, SchedulingClass;
    }
    [StructLayout(LayoutKind.Sequential)]
    private struct ExtendedLimits {
        public BasicLimits Basic;
        public ulong ReadOperations, WriteOperations, OtherOperations;
        public ulong ReadBytes, WriteBytes, OtherBytes;
        public UIntPtr ProcessMemory, JobMemory, PeakProcessMemory, PeakJobMemory;
    }

    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    private static extern SafeFileHandle CreateJobObject(IntPtr security, string name);
    [DllImport("kernel32.dll", SetLastError=true)]
    private static extern bool SetInformationJobObject(SafeFileHandle job, int kind, ref ExtendedLimits limits, uint size);
    [DllImport("kernel32.dll", SetLastError=true)]
    private static extern bool DuplicateHandle(IntPtr source, SafeFileHandle job, IntPtr target, out IntPtr copy,
        uint access, bool inherit, uint options);
    [DllImport("kernel32.dll", SetLastError=true)]
    private static extern bool AssignProcessToJobObject(SafeFileHandle job, IntPtr process);

    public static void Register(int ownerPid) {
        const int JobObjectExtendedLimitInformation = 9;
        const uint KillOnJobClose = 0x2000;
        using (var helper = Process.GetCurrentProcess())
        using (var owner = Process.GetProcessById(ownerPid))
        using (var job = CreateJobObject(IntPtr.Zero, null)) {
            if (job.IsInvalid) throw new Win32Exception();
            var ownerHandle = owner.Handle;
            if (owner.StartTime.ToUniversalTime() > helper.StartTime.ToUniversalTime())
                throw new InvalidOperationException("Process owner has already exited.");
            var limits = new ExtendedLimits();
            limits.Basic.LimitFlags = KillOnJobClose;
            if (!SetInformationJobObject(job, JobObjectExtendedLimitInformation, ref limits,
                    (uint)Marshal.SizeOf(typeof(ExtendedLimits)))) throw new Win32Exception();
            // Only the launcher keeps the job alive. Its children inherit membership, not this handle.
            IntPtr ownerCopy;
            if (!DuplicateHandle(helper.Handle, job, ownerHandle, out ownerCopy, 0, false, 0))
                throw new Win32Exception();
            if (!AssignProcessToJobObject(job, ownerHandle)) throw new Win32Exception();
        }
    }
}
'@
[OwnedProcessJob]::Register($OwnerProcessId)
