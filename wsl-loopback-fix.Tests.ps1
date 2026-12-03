#Requires -RunAsAdministrator

BeforeAll {
    $script:Path = Join-Path $PSScriptRoot 'wsl-loopback-fix.ps1'
    $script:Shell = (Get-Process -Id $PID).Path

    function Invoke-Fix {
        param([string]$Arguments)

        $command = "& ([scriptblock]::Create((Get-Content -Raw -LiteralPath '$script:Path'))) $Arguments"
        $output = & $script:Shell -NoProfile -NonInteractive -Command $command 2>&1 | Out-String
        [pscustomobject]@{ Output = $output.Trim(); ExitCode = $LASTEXITCODE }
    }

    function Get-FixFilter {
        $file = Join-Path $TestDrive 'filters.xml'
        $null = netsh.exe wfp show filters "file=$file"
        ([xml](Get-Content -Raw -LiteralPath $file)).SelectNodes("//filters/item[starts-with(displayData/name, 'wsl-loopback-fix')]")
    }

    $null = Invoke-Fix '-Remove'
}

AfterAll {
    $null = Invoke-Fix '-Remove'
}

Describe 'wsl-loopback-fix' {
    It 'changes nothing with -WhatIf' {
        $result = Invoke-Fix '-WhatIf'

        $result.ExitCode | Should -Be 0
        Get-FixFilter | Should -HaveCount 0
    }

    It 'binds switches that are given a value' {
        $result = Invoke-Fix '-Remove:$false -WhatIf:$true -Confirm:$false'

        $result.ExitCode | Should -Be 0
        $result.Output | Should -Match 'What if: .*"Add filter"'
        Get-FixFilter | Should -HaveCount 0
    }

    It 'installs' {
        $result = Invoke-Fix

        $result.ExitCode | Should -Be 0
        $result.Output | Should -Be 'wsl-loopback-fix installed.'
        Get-FixFilter | Should -HaveCount 2
    }

    It 'adds one persistent filter to each layer that permits and never matches' {
        $filters = Get-FixFilter

        $filters.layerKey | Sort-Object | Should -Be 'FWPM_LAYER_OUTBOUND_TRANSPORT_V4', 'FWPM_LAYER_OUTBOUND_TRANSPORT_V6'
        foreach ($filter in $filters) {
            $filter.flags.item | Should -Be 'FWPM_FILTER_FLAG_PERSISTENT'
            $filter.action.type | Should -Be 'FWP_ACTION_PERMIT'
            $filter.filterCondition.item.fieldKey | Should -Be 'FWPM_CONDITION_INTERFACE_INDEX'
            $filter.filterCondition.item.matchType | Should -Be 'FWP_MATCH_EQUAL'
            $filter.filterCondition.item.conditionValue.uint32 | Should -Be '4294967280'
        }
    }

    It 'makes both layers non-empty' {
        $counters = Get-CimInstance -ClassName Win32_PerfRawData_Counters_WFPFilterCount

        $counters.FWPMLAYEROUTBOUNDTRANSPORTV4 | Should -BeGreaterThan 0
        $counters.FWPMLAYEROUTBOUNDTRANSPORTV6 | Should -BeGreaterThan 0
    }

    It 'changes nothing when already installed' {
        $before = (Get-FixFilter).filterId
        $result = Invoke-Fix

        $result.ExitCode | Should -Be 0
        $result.Output | Should -Be 'wsl-loopback-fix is already installed.'
        (Get-FixFilter).filterId | Should -Be $before
    }

    It 'removes' {
        $result = Invoke-Fix '-Remove'

        $result.ExitCode | Should -Be 0
        $result.Output | Should -Be 'wsl-loopback-fix removed.'
        Get-FixFilter | Should -HaveCount 0
    }

    It 'changes nothing when removing and not installed' {
        $result = Invoke-Fix '-Remove'

        $result.ExitCode | Should -Be 0
        $result.Output | Should -Be 'wsl-loopback-fix is not installed.'
    }

    It 'runs piped to Invoke-Expression without ending or changing the session' {
        $command = "Get-Content -Raw -LiteralPath '$script:Path' | Invoke-Expression; `"`$ErrorActionPreference`""
        $output = & $script:Shell -NoProfile -NonInteractive -Command $command 2>&1 | Out-String

        $LASTEXITCODE | Should -Be 0
        ($output.Trim() -split '\r?\n') | Should -Be 'wsl-loopback-fix installed.', 'Continue'
    }
}
