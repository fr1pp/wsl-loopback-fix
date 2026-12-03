@{
    IncludeDefaultRules = $true
    ExcludeRules        = @('PSAvoidUsingWriteHost')
    Rules               = @{
        PSUseCompatibleSyntax = @{
            Enable         = $true
            TargetVersions = @('5.1', '7.0')
        }
    }
}
