# Settings for PSScriptAnalyzer, Microsoft's PowerShell code checker.
@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # Get-WmiObject is the fallback for Windows 7 / PowerShell 2.0, which has no CIM commands.
        'PSAvoidUsingWMICmdlet',
        # Check-Os, Check-Cpu and so on read more clearly than approved verbs like Test-Os.
        'PSUseApprovedVerbs',
        # Coloured terminal output is intended for the technician running the check.
        'PSAvoidUsingWriteHost',
        'PSUseSingularNouns'
    )
}
