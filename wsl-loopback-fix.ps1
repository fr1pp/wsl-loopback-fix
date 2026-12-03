# The parameters are declared here so that callers can bind them by name. The work runs in a child scope
# so that piping the script to Invoke-Expression leaves nothing else behind in the caller's session.
[CmdletBinding(SupportsShouldProcess)]
param([switch]$Remove)

& {
    [CmdletBinding(SupportsShouldProcess)]
    param([switch]$Remove)

    $ErrorActionPreference = 'Stop'

    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'wsl-loopback-fix needs administrator rights. Run it from an elevated PowerShell.'
    }

    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

namespace WslLoopbackFix
{
    public static class Filter
    {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct FWPM_DISPLAY_DATA0 { public string name; public string description; }

        [StructLayout(LayoutKind.Sequential)]
        struct FWP_BYTE_BLOB { public uint size; public IntPtr data; }

        [StructLayout(LayoutKind.Sequential)]
        struct FWP_VALUE0 { public uint type; public UIntPtr value; }

        [StructLayout(LayoutKind.Sequential)]
        struct FWPM_FILTER_CONDITION0 { public Guid fieldKey; public uint matchType; public FWP_VALUE0 conditionValue; }

        [StructLayout(LayoutKind.Sequential)]
        struct FWPM_ACTION0 { public uint type; public Guid filterType; }

        [StructLayout(LayoutKind.Sequential)]
        struct FWPM_FILTER0
        {
            public Guid filterKey;
            public FWPM_DISPLAY_DATA0 displayData;
            public uint flags;
            public IntPtr providerKey;
            public FWP_BYTE_BLOB providerData;
            public Guid layerKey;
            public Guid subLayerKey;
            public FWP_VALUE0 weight;
            public uint numFilterConditions;
            public IntPtr filterCondition;
            public FWPM_ACTION0 action;
            public ulong rawContext;
            public ulong rawContextPadding;
            public IntPtr reserved;
            public ulong filterId;
            public FWP_VALUE0 effectiveWeight;
        }

        [DllImport("fwpuclnt.dll")]
        static extern uint FwpmEngineOpen0(IntPtr serverName, uint authnService, IntPtr authIdentity, IntPtr session, out IntPtr engineHandle);

        [DllImport("fwpuclnt.dll")]
        static extern uint FwpmEngineClose0(IntPtr engineHandle);

        [DllImport("fwpuclnt.dll")]
        static extern uint FwpmFilterAdd0(IntPtr engineHandle, ref FWPM_FILTER0 filter, IntPtr sd, out ulong id);

        [DllImport("fwpuclnt.dll")]
        static extern uint FwpmFilterDeleteByKey0(IntPtr engineHandle, ref Guid key);

        const uint RPC_C_AUTHN_WINNT = 10;
        const uint FWPM_FILTER_FLAG_PERSISTENT = 1;
        const uint FWP_ACTION_PERMIT = 0x1002;
        const uint FWP_MATCH_EQUAL = 0;
        const uint FWP_UINT32 = 3;
        const uint FWP_E_FILTER_NOT_FOUND = 0x80320003;
        const uint FWP_E_ALREADY_EXISTS = 0x80320009;
        const uint NoSuchInterface = 0xfffffff0;
        static readonly Guid FWPM_CONDITION_INTERFACE_INDEX = new Guid("667fd755-d695-434a-8af5-d3835a1259bc");

        static IntPtr Open()
        {
            IntPtr engine;
            Check(FwpmEngineOpen0(IntPtr.Zero, RPC_C_AUTHN_WINNT, IntPtr.Zero, IntPtr.Zero, out engine));
            return engine;
        }

        static void Check(uint result)
        {
            if (result != 0) throw new Win32Exception(unchecked((int)result));
        }

        public static bool Add(Guid key, Guid layer, string name)
        {
            var condition = new FWPM_FILTER_CONDITION0();
            condition.fieldKey = FWPM_CONDITION_INTERFACE_INDEX;
            condition.matchType = FWP_MATCH_EQUAL;
            condition.conditionValue.type = FWP_UINT32;
            condition.conditionValue.value = (UIntPtr)NoSuchInterface;

            IntPtr engine = Open();
            IntPtr conditionPointer = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(FWPM_FILTER_CONDITION0)));
            try
            {
                Marshal.StructureToPtr(condition, conditionPointer, false);
                var filter = new FWPM_FILTER0();
                filter.filterKey = key;
                filter.displayData.name = name;
                filter.flags = FWPM_FILTER_FLAG_PERSISTENT;
                filter.layerKey = layer;
                filter.numFilterConditions = 1;
                filter.filterCondition = conditionPointer;
                filter.action.type = FWP_ACTION_PERMIT;

                ulong id;
                uint result = FwpmFilterAdd0(engine, ref filter, IntPtr.Zero, out id);
                if (result == FWP_E_ALREADY_EXISTS) return false;
                Check(result);
                return true;
            }
            finally
            {
                Marshal.FreeHGlobal(conditionPointer);
                FwpmEngineClose0(engine);
            }
        }

        public static bool Remove(Guid key)
        {
            IntPtr engine = Open();
            try
            {
                uint result = FwpmFilterDeleteByKey0(engine, ref key);
                if (result == FWP_E_FILTER_NOT_FOUND) return false;
                Check(result);
                return true;
            }
            finally
            {
                FwpmEngineClose0(engine);
            }
        }
    }
}
'@

    $filters = @(
        @{ Key = '41b66a8d-89fd-4da4-b288-4ef48e06ffde'; Layer = '09e61aea-d214-46e2-9b21-b26b0b2f28c8'; Name = 'wsl-loopback-fix (IPv4)' }
        @{ Key = '9de0d2b6-a354-4d93-a214-dc76dd22acdc'; Layer = 'e1735bde-013f-4655-b351-a49e15762df0'; Name = 'wsl-loopback-fix (IPv6)' }
    )

    $changed = $false
    foreach ($filter in $filters) {
        if ($Remove) {
            if ($PSCmdlet.ShouldProcess($filter.Name, 'Remove filter')) {
                $changed = [WslLoopbackFix.Filter]::Remove($filter.Key) -or $changed
            }
        } elseif ($PSCmdlet.ShouldProcess($filter.Name, 'Add filter')) {
            $changed = [WslLoopbackFix.Filter]::Add($filter.Key, $filter.Layer, $filter.Name) -or $changed
        }
    }

    if ($WhatIfPreference) { return }
    $message = if ($Remove) {
        if ($changed) { 'wsl-loopback-fix removed.' } else { 'wsl-loopback-fix is not installed.' }
    } elseif ($changed) {
        'wsl-loopback-fix installed.'
    } else {
        'wsl-loopback-fix is already installed.'
    }
    Write-Host $message
} @PSBoundParameters
