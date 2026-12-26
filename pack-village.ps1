#requires -Version 7.6
# Developer-only build. No SDK, installer, account data or user saves in the ZIP.
param([switch]$VerifyOnly,[switch]$Rehearsal)
if($Rehearsal -and !$VerifyOnly){throw 'Rehearsals are local verification only'}
$ErrorActionPreference='Stop'
$root=$PSScriptRoot
Set-Location -LiteralPath $root
$git='C:\Program Files\Git\cmd\git.exe'
if(!(Test-Path -LiteralPath $git)){$git=(Get-Command git.exe).Source}
if((& $git rev-parse --show-toplevel) -ne $root.Replace('\','/')){throw 'Use the co-op repository'}
Add-Type -Path .\src\Guard.cs
$guard=[WitchfireCoop.Guard]
$guard::Direct($root)
$inventory=& .\src\NativeFiles.ps1
$code=$inventory.Compiler+@('launcher/Village.cs','launcher/Characters.cs','launcher/Deployment.cs','launcher/Expedition.cs')
$defines=[string[]]@('NATIVE')
if($Rehearsal){
    $code+=@('tests/TrialWindow.cs')
    $defines=[string[]]@('NATIVE','TRIAL_WINDOWS')
}
$inputs=$code+$inventory.Scripts+@('launcher/Play.cmd','VILLAGE.md','src/NativeFiles.ps1','src/NativeStarter.ps1','pack-village.ps1','tests/CompiledLauncher.cs')
foreach($path in $inputs){$guard::Direct((Join-Path $root $path))}
$rev=& $git rev-parse --short HEAD
if(!$VerifyOnly){
    $changes=@(& $git status --porcelain -- $inputs)
    if($LASTEXITCODE -or $changes.Count){throw 'Commit reviewed launcher files before packaging'}
}
$check="$root\work\build-$([guid]::NewGuid().ToString('N'))"
$stage="$check\client"
$runtime="$stage\runtime"
$guard::Direct($check)
if(Test-Path -LiteralPath $check){throw 'Occupied build directory'}
[void][IO.Directory]::CreateDirectory("$stage\src")
[void][IO.Directory]::CreateDirectory("$stage\downloads")

# Official Windows x64 runtime ZIP and SHA-512 from
# https://builds.dotnet.microsoft.com/dotnet/release-metadata/10.0/releases.json
$runtimeZip="$root\downloads\dotnet-runtime-10.0.16-win-x64.zip"
$expected='49D59ABED15D08C1369A9B8B4441DC472EF95A915D38C0C1090D0B2D6B5FA9E430CF4E6A410629AFEAB54DAC4B3B0D102EBCDC07AE3930F5954DCF8FE0C30858'
$guard::Direct($runtimeZip)
$stream=[IO.File]::OpenRead($runtimeZip)
try{
    if([Convert]::ToHexString([Security.Cryptography.SHA512]::HashData($stream)) -cne $expected){throw 'Unexpected .NET runtime package'}
    $stream.Position=0
    $zip=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Read)
    try{
        $runtimeFiles=@($zip.Entries | Where-Object Name | ForEach-Object {"runtime/"+$_.FullName})
        [IO.Compression.ZipFileExtensions]::ExtractToDirectory($zip,$runtime)
    }finally{$zip.Dispose()}
}finally{$stream.Dispose()}
$dotnet="$runtime\dotnet.exe"
$sig=Get-AuthenticodeSignature -LiteralPath $dotnet
if($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notlike '*Microsoft Corporation*'){throw 'Unexpected .NET host signature'}
$ue='downloads/UE4SS_v4.0.0.zip'
$guard::Direct("$root\$ue")
[IO.File]::Copy("$root\$ue","$stage\$ue")
if($guard::Hash("$stage\$ue") -cne '251AD0D1381A241750E036F5918CBF2B5D7EC58EBC608CB2DD09D459D0C81E45'){throw 'Unexpected loader ZIP'}
foreach($name in $inventory.Scripts+@('VILLAGE.md')){[IO.File]::Copy("$root\$name","$stage\$name")}
if($Rehearsal){
    $guard::Direct("$root\tests\RescueRun.lua")
    [IO.File]::AppendAllText("$stage\src\NativePlay.lua",[Environment]::NewLine+[IO.File]::ReadAllText("$root\tests\RescueRun.lua"))
}
[IO.File]::Copy("$root\launcher\Play.cmd","$stage\Play.cmd")
$config='{"runtimeOptions":{"tfm":"net10.0","framework":{"name":"Microsoft.NETCore.App","version":"10.0.16"}}}'
[IO.File]::WriteAllText("$stage\Village.runtimeconfig.json",$config)

# Use the existing level-one schema, stripping identifiers and dates. No
# real save is read. Sort keys so two builds produce the same data hashes.
. .\src\NativeStarter.ps1
$preset=New-VillageCharacter
$preset.Remove('GUID')
$preset.Remove('LastPlayedDate')
foreach($item in $preset.Save.PlayerController.ItemStorage.SaveLoadItemDataContainers){$item.Remove('dateTimeAdded')}
function ConvertTo-OrderedData($value){
    if($value -is [Collections.IDictionary]){
        $result=[ordered]@{}
        foreach($key in $value.Keys | Sort-Object -CaseSensitive -Culture en-US){$result[$key]=ConvertTo-OrderedData $value[$key]}
        return $result
    }
    if($value -is [array]){return ,@(foreach($entry in $value){ConvertTo-OrderedData $entry})}
    return $value
}
$data=ConvertTo-OrderedData $preset
[IO.File]::WriteAllText("$stage\starter.json",($data | ConvertTo-Json -Depth 32 -Compress))
$manifest='namespace WitchfireCoop { internal static class BuildData {'+
    'internal const string PresetHash="'+$guard::Hash("$stage\starter.json")+'";'+
    'internal const string ScriptHash="'+$guard::Revision($stage,$inventory.Scripts)+'";'+
    'internal static readonly string[] Scripts={"'+($inventory.Scripts -join '","')+'"}; }}'

# Compile the shared Steam and Unreal code and the console entry point with
# Roslyn using the exact managed libraries shipped in the private runtime.
$refs=[Collections.Generic.List[Microsoft.CodeAnalysis.MetadataReference]]::new()
foreach($file in Get-ChildItem -LiteralPath "$runtime\shared\Microsoft.NETCore.App\10.0.16" -Filter '*.dll' -File | Sort-Object Name){
    try{[void][Reflection.AssemblyName]::GetAssemblyName($file.FullName)}catch [BadImageFormatException]{continue}
    $refs.Add([Microsoft.CodeAnalysis.MetadataReference]::CreateFromFile($file.FullName))
}
function Build-Console([string]$Folder,[switch]$Test){
    $files=$code
    if($Test){$files=$code+@('tests/CompiledLauncher.cs')}
    $trees=[Collections.Generic.List[Microsoft.CodeAnalysis.SyntaxTree]]::new()
    $parse=[Microsoft.CodeAnalysis.CSharp.CSharpParseOptions]::Default.WithPreprocessorSymbols($defines)
    foreach($name in $files){
        $source=[IO.File]::ReadAllText("$root\$name")
        $trees.Add([Microsoft.CodeAnalysis.CSharp.CSharpSyntaxTree]::ParseText($source,$parse,$name))
    }
    $trees.Add([Microsoft.CodeAnalysis.CSharp.CSharpSyntaxTree]::ParseText($manifest))
    $opts=[Microsoft.CodeAnalysis.CSharp.CSharpCompilationOptions]::new([Microsoft.CodeAnalysis.OutputKind]::ConsoleApplication)
    $opts=$opts.WithOptimizationLevel([Microsoft.CodeAnalysis.OptimizationLevel]::Release).WithDeterministic($true)
    if($Test){$opts=$opts.WithMainTypeName('WitchfireCoop.CompiledTests')}
    $assembly=[Microsoft.CodeAnalysis.CSharp.CSharpCompilation]::Create('Village',$trees,$refs,$opts)
    $out=[IO.File]::Open("$Folder\Village.dll",[IO.FileMode]::CreateNew)
    try{$result=$assembly.Emit($out)}finally{$out.Dispose()}
    if(!$result.Success){throw ($result.Diagnostics -join [Environment]::NewLine)}
}
Build-Console $stage
$files=@('Play.cmd','Village.dll','Village.runtimeconfig.json','starter.json','VILLAGE.md',$ue)+$inventory.Scripts+$runtimeFiles
$build="$check\candidate.zip"
[IO.Compression.ZipFile]::CreateFromDirectory($stage,$build)
$zip=[IO.Compression.ZipFile]::OpenRead($build)
try{
    $actual=@($zip.Entries | Where-Object Name | ForEach-Object FullName)
    if($actual.Count -ne $files.Count -or (Compare-Object $actual $files -CaseSensitive) -or
        ($actual -match '\.(?:ps1|psm1|psd1|cs|sav|pdb)$')){throw 'Unexpected release contents'}
    [IO.Compression.ZipFileExtensions]::ExtractToDirectory($zip,"$check\clean")
}finally{$zip.Dispose()}
$guard::VerifySnapshot($stage,"$check\clean")
& "$check\clean\runtime\dotnet.exe" "$check\clean\Village.dll" verify
if($LASTEXITCODE){throw 'Release verification failed'}

# Simulate Windows marking every extracted file as an Internet download.
# Only the disposable extraction is tagged, never the release or source.
$clean="$check\clean"
if([IO.DriveInfo]::new([IO.Path]::GetPathRoot($clean)).DriveFormat -eq 'NTFS'){
    foreach($file in Get-ChildItem -LiteralPath $clean -File -Recurse -Force){
        $guard::Direct($file.FullName)
        Set-Content -LiteralPath $file.FullName -Stream Zone.Identifier -Value @('[ZoneTransfer]','ZoneId=3') -Encoding ascii
    }
    if(!(Get-Content -LiteralPath "$clean\Village.dll" -Stream Zone.Identifier | Where-Object {$_ -eq 'ZoneId=3'})){
        throw 'Download test did not apply the Internet zone'
    }
    'Marked the clean extraction as downloaded for the menu test.'
}
$menu=@('J','BAD','J','','Q') | & "$clean\Play.cmd"
if($LASTEXITCODE -or !($menu -match 'seven characters') -or @($menu -match 'Host a friend').Count -ne 3 -or
   (Test-Path -LiteralPath "$clean\profiles") -or (Test-Path -LiteralPath "$clean\work")){
    throw "Offline launcher retry test failed. $menu"
}
'PASS Play.cmd, Join, invalid code, retry, cancel and quit'
$test="$check\offline"
[void][IO.Directory]::CreateDirectory($test)
Build-Console $test -Test
[IO.File]::Copy("$stage\Village.runtimeconfig.json","$test\Village.runtimeconfig.json")
& $dotnet "$test\Village.dll" $stage
if($LASTEXITCODE){throw 'Compiled launcher tests failed'}
"Verified $($actual.Count) packaged files. Clean extraction $check\clean"
if($Rehearsal){[IO.File]::WriteAllText("$check\trial.txt",$guard::Hash("$clean\Village.dll"))}
if($VerifyOnly){return}
$destination="$root\release\Witchfire-Village-$rev.zip"
$guard::Direct($destination)
[void][IO.Directory]::CreateDirectory("$root\release")
[IO.File]::Copy($build,$destination,$false)
if($guard::Hash($build) -cne $guard::Hash($destination)){throw 'Release copy failed'}
$destination
"SHA256 $($guard::Hash($destination))"
