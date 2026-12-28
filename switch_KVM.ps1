<#
.SYNOPSIS
    Switches monitor input sources via DDC/CI (VCP Code 0x60) for KVM setups.

.USAGE
    Switch using a decimal or hex input code (defaults to MonitorIndex 0):
        .\switch_KVM.ps1 27
        .\switch_KVM.ps1 0x1B

    Specify a different monitor index (if using multiple active screens):
        .\switch_KVM.ps1 27 -MonitorIndex 1

    List detected monitors and their index numbers:
        .\switch_KVM.ps1 -List

    Check the currently active input code on a monitor:
        .\switch_KVM.ps1 -Test
        .\switch_KVM.ps1 -Test -MonitorIndex 0

.COMMON VCP INPUT CODES (VCP 0x60)
    Input Source     | Hex  | Decimal
    -----------------|------|--------
    VGA-1            | 0x01 | 1
    VGA-2            | 0x02 | 2
    DVI-1            | 0x03 | 3
    DVI-2            | 0x04 | 4
    DisplayPort-1    | 0x0F | 15
    DisplayPort-2    | 0x10 | 16
    HDMI-1           | 0x11 | 17
    HDMI-2           | 0x12 | 18
    USB-C (Common)   | 0x1B | 27
#>

param(
    [Parameter(Mandatory=$false, Position=0)]
    [uint32]$InputCode,

    [Parameter(Mandatory=$false)]
    [int]$MonitorIndex = 1,

    [switch]$List,
    [switch]$Test
)

$DdcCiCode = @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public class MonitorKvm
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
    public struct PHYSICAL_MONITOR
    {
        public IntPtr hPhysicalMonitor;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
        public string szPhysicalMonitorDescription;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int left, top, right, bottom; }

    public delegate bool MonitorEnumDelegate(IntPtr hMonitor, IntPtr hdcMonitor, ref RECT lprcMonitor, IntPtr dwData);

    [DllImport("user32.dll")]
    public static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr lprcClip, MonitorEnumDelegate lpfnEnum, IntPtr dwData);

    [DllImport("dxva2.dll", SetLastError = true)]
    public static extern bool GetNumberOfPhysicalMonitorsFromHMONITOR(IntPtr hMonitor, ref uint pdwNumberOfPhysicalMonitors);

    [DllImport("dxva2.dll", SetLastError = true)]
    public static extern bool GetPhysicalMonitorsFromHMONITOR(IntPtr hMonitor, uint dwPhysicalMonitorArraySize, [Out] PHYSICAL_MONITOR[] pPhysicalMonitorArray);

    [DllImport("dxva2.dll", SetLastError = true)]
    public static extern bool DestroyPhysicalMonitors(uint dwPhysicalMonitorArraySize, PHYSICAL_MONITOR[] pPhysicalMonitorArray);

    [DllImport("dxva2.dll", SetLastError = true)]
    public static extern bool SetVCPFeature(IntPtr hMonitor, byte bVCPCode, uint dwNewValue);

    [DllImport("dxva2.dll", SetLastError = true)]
    public static extern bool GetVCPFeatureAndVCPFeatureReply(IntPtr hMonitor, byte bVCPCode, IntPtr pvct, ref uint pdwCurrentValue, ref uint pdwMaximumValue);

    private static List<IntPtr> GetHMonitors()
    {
        List<IntPtr> hMonitors = new List<IntPtr>();
        EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, delegate (IntPtr hMonitor, IntPtr hdcMonitor, ref RECT lprcMonitor, IntPtr dwData)
        {
            hMonitors.Add(hMonitor);
            return true;
        }, IntPtr.Zero);
        return hMonitors;
    }

    public static void ListMonitors()
    {
        var hMonitors = GetHMonitors();
        for (int i = 0; i < hMonitors.Count; i++)
        {
            uint count = 0;
            GetNumberOfPhysicalMonitorsFromHMONITOR(hMonitors[i], ref count);
            PHYSICAL_MONITOR[] pMons = new PHYSICAL_MONITOR[count];
            if (GetPhysicalMonitorsFromHMONITOR(hMonitors[i], count, pMons))
            {
                Console.WriteLine(string.Format("Index {0}: {1}", i, pMons[0].szPhysicalMonitorDescription));
                DestroyPhysicalMonitors(count, pMons);
            }
        }
    }

    public static uint GetInputSource(int monitorIndex)
    {
        var hMonitors = GetHMonitors();
        if (monitorIndex < 0 || monitorIndex >= hMonitors.Count)
            throw new ArgumentOutOfRangeException("MonitorIndex", "Monitor index out of range.");

        uint count = 0;
        GetNumberOfPhysicalMonitorsFromHMONITOR(hMonitors[monitorIndex], ref count);
        PHYSICAL_MONITOR[] pMons = new PHYSICAL_MONITOR[count];
        GetPhysicalMonitorsFromHMONITOR(hMonitors[monitorIndex], count, pMons);

        try
        {
            uint current = 0, max = 0;
            if (!GetVCPFeatureAndVCPFeatureReply(pMons[0].hPhysicalMonitor, 0x60, IntPtr.Zero, ref current, ref max))
            {
                throw new Exception("GetVCPFeature failed. Win32 Error: " + Marshal.GetLastWin32Error());
            }
            return current;
        }
        finally
        {
            DestroyPhysicalMonitors(count, pMons);
        }
    }

    public static void SetInputSource(int monitorIndex, uint inputValue)
    {
        var hMonitors = GetHMonitors();
        if (monitorIndex < 0 || monitorIndex >= hMonitors.Count)
            throw new ArgumentOutOfRangeException("MonitorIndex", "Monitor index out of range.");

        uint count = 0;
        GetNumberOfPhysicalMonitorsFromHMONITOR(hMonitors[monitorIndex], ref count);
        PHYSICAL_MONITOR[] pMons = new PHYSICAL_MONITOR[count];
        GetPhysicalMonitorsFromHMONITOR(hMonitors[monitorIndex], count, pMons);

        try
        {
            if (!SetVCPFeature(pMons[0].hPhysicalMonitor, 0x60, inputValue))
            {
                throw new Exception("SetVCPFeature failed. Win32 Error: " + Marshal.GetLastWin32Error());
            }
        }
        finally
        {
            DestroyPhysicalMonitors(count, pMons);
        }
    }
}
"@

Add-Type -TypeDefinition $DdcCiCode -Language CSharp

try {
    if ($List) {
        [MonitorKvm]::ListMonitors()
    }
    elseif ($Test) {
        $current = [MonitorKvm]::GetInputSource($MonitorIndex)
        Write-Host "Current Input Code on Monitor $MonitorIndex : 0x$($current.ToString('X2')) (Decimal: $current)" -ForegroundColor Cyan
    }
    elseif ($PSBoundParameters.ContainsKey('InputCode')) {
        [MonitorKvm]::SetInputSource($MonitorIndex, $InputCode)
        Write-Host "Successfully sent 0x$($InputCode.ToString('X2')) (Decimal: $InputCode) to monitor $MonitorIndex." -ForegroundColor Green
    }
    else {
        Write-Warning "Please provide an InputCode (e.g., .\switch_KVM.ps1 27), or use -List or -Test."
    }
}
catch {
    Write-Error $_
}
