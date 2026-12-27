# Stable SemVer tags only. Keep numeric order even across 0.9.x -> 0.10.0.
function ConvertTo-PackageVersion([string]$Text) {
    if($Text -cnotmatch '\A(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:\r?\n)?\z'){
        throw 'VERSION must contain one MAJOR.MINOR.PATCH number.'
    }
    return [version]::Parse($Text.TrimEnd())
}

function Assert-NewPackage([version]$Version,[string[]]$Existing){
    foreach($name in $Existing){
        if($name -match '^Witchfire-Village-v(.+)\.zip$'){
            $prior=ConvertTo-PackageVersion $Matches[1]
            if($prior -ge $Version){throw "Bump VERSION above $prior before packaging."}
        }
    }
}
