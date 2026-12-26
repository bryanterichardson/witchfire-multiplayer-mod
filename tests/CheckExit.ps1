param([Parameter(Mandatory)][string]$Stage)
$ErrorActionPreference='Stop'
# Witchfire can exit after creating a crash report and still leave enough
# valid samples for a motion test to pass. Check only this run's two folders.
foreach($role in 'Host','Guest'){
    $folder=Join-Path $Stage "$role\Witchfire\Saved\Crashes"
    if((Test-Path -LiteralPath $folder) -and
        (Get-ChildItem -LiteralPath $folder -Directory | Where-Object {
            Test-Path -LiteralPath (Join-Path $_.FullName 'CrashContext.runtime-xml')
        })){
        throw "Witchfire reported a crash in the $role window. Test failed. See $folder"
    }
}
