#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-Location -LiteralPath (Split-Path $PSScriptRoot -Parent)
$files='Guard','Room','SteamApi','SteamParty','PartyRules','NativeLink' | ForEach-Object {"src/$_.cs"}
Add-Type -Path $files -CompilerOptions '/define:NATIVE'
if([WitchfireCoop.Room]::Version -notlike 'WFN1-*-Village'){throw 'Wrong protocol'}
function New-GameSocket {
    $s=[Net.Sockets.UdpClient]::new([Net.IPEndPoint]::new([Net.IPAddress]::Loopback,0))
    $s.Client.ReceiveTimeout=1500
    $s
}
function Send-Sample($from,$port,$bytes) {
    if($from.Send($bytes,$bytes.Length,'127.0.0.1',$port) -ne $bytes.Length){throw 'Short send'}
}
function Assert-Arrival($to,$port,$expected){
    $src=[Net.IPEndPoint]::new([Net.IPAddress]::Any,0)
    $bytes=$to.Receive([ref]$src)
    if($src.Port -ne $port -or $src.Address -ne [Net.IPAddress]::Loopback -or
        [Convert]::ToBase64String($bytes) -cne [Convert]::ToBase64String($expected)){throw 'Changed datagram or port'}
}
function Wait-Exchange([scriptblock]$Ready) {
    $clock=[Diagnostics.Stopwatch]::StartNew()
    while(!(& $Ready)){
        if($a.Failure -or $b.Failure -or $clock.Elapsed.TotalSeconds -gt 3){throw "Exchange failed $($a.Failure) $($b.Failure)"}
        Start-Sleep -Milliseconds 15
    }
}
$server=New-GameSocket
$guest=New-GameSocket
$extra=New-GameSocket
try{
    $port=$server.Client.LocalEndPoint.Port
    if(![WitchfireCoop.NativeLink]::Owned($port,$PID) -or [WitchfireCoop.NativeLink]::Owned($port,$PID+1)){throw 'Wrong PID accepted'}
    $a,$b=[WitchfireCoop.NativeLink]::LocalPair($port,$true)
    $a.Attach($PID)
    $b.Attach($PID)
    Wait-Exchange {$a.Peer.Phase -eq 1 -and $b.Peer.Phase -eq 1}
    if($b.Peer.Other -ne 1 -or $a.Peer.Other -ne 0){throw "Host destination missing"}
    $a.Publish(2,0,0,1)
    $b.Publish(2,0,197121,394500)
    Wait-Exchange {$a.Peer.Phase -eq 2 -and $a.Peer.Self -eq 197121 -and $a.Peer.Other -eq 394500}
    Send-Sample $guest $b.Port ([byte[]](1,2))
    Start-Sleep -Milliseconds 350
    if($server.Available -or $b.Sent){throw 'Forwarding during Base'}
    $a.Publish(3,-4321,1,1)
    Wait-Exchange {$b.Peer.Phase -eq 3 -and $b.Peer.Seed -eq -4321 -and $b.Peer.Self -eq 1 -and $b.Peer.Other -eq 1 -and $a.Peer.Phase -eq 2}
    foreach($size in 1,9,1232,1300,4096) {
        $data=[byte[]]::new($size)
        [Random]::Shared.NextBytes($data)
        Send-Sample $guest $b.Port $data
        Assert-Arrival $server $a.Port $data
        Send-Sample $server $a.Port $data
        Assert-Arrival $guest $b.Port $data
    }
    Send-Sample $extra $b.Port ([byte[]](3,4))
    Send-Sample $extra $a.Port ([byte[]](3,4))
    $a.Publish(4,-4321,256,257)
    $b.Publish(4,-4321,257,256)
    Wait-Exchange {$a.Peer.Phase -eq 4 -and $b.Peer.Phase -eq 4}
    if($server.Available -or $guest.Available -or $a.Received -ne 5 -or $b.Received -ne 5 -or
        $a.Peer.Self -ne 257 -or $b.Peer.Self -ne 256){throw 'Unexpected traffic or character identity'}
    $a.PublishCue('21,1,3599,900,1048575,1,1,30,0,0,0,0,524288,262144,131072,65536,32768,16384,8192,5,4,17')
    $b.PublishCue('32,3,20,1799,0,1,0,0,1,1,0,0,0,0,0,0,0,0,0,2,0,268435455')
    Wait-Exchange {$a.LatestCue.Serial -eq 32 -and $b.LatestCue.Serial -eq 21}
    if(!$a.LatestCue.Value.EndsWith(',2,0,268435455') -or !$b.LatestCue.Value.EndsWith(',5,4,17')){throw 'Equipment fields lost'}
    $b.PublishCue('45,3,20,1799,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,2,0,268435456')
    $a.PublishCue('46,1,3599,900,1,1,1,20,0,0,0,0,0,0,0,0,0,0,0,3,2,-1')
    $b.PublishCue('43,3,20,1799,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,2,2,0')
    $b.PublishCue('44,3,20,1799,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,6,0,0')
    $a.PublishCue('29,1,3599,900,1,1,1,20,0,0,0,0,0,0,0,0,0,0,0,3,6,0')
    $b.PublishCue('33,3,20,1799,0,1,1,100,0,1,0,0,0,0,0,0,0,0,0,0,0,0')
    $b.PublishCue('34,3,3600,1799,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0')
    $a.PublishCue('23,1,3599,900,1,1,1,20,0,0,0,1,0,0,0,0,0,0,0,0,0,0')
    $b.PublishCue('39,3,20,1799,0,1,0,0,0,2,2048,0,0,0,0,0,0,0,0,0,0,0')
    $b.PublishCue('40,3,20,1799,0,1,0,0,0,2,1,65536,0,0,0,0,0,0,0,0,0,0')
    $b.PublishCue('41,3,20,1799,0,1,0,0,0,2,1,0,1,0,0,0,0,0,0,0,0,0')
    $a.PublishCue('24,1,3599,900,1,1,1,20,0,0,0,0,2,0,0,0,0,0,0,0,0,0')
    $a.PublishCue('25,1,3599,900,1048576,1,1,20,0,0,0,0,0,0,0,0,0,0,0,0,0,0')
    $a.PublishCue('26,1,3599,900,1,1,1,20,0,0,0,0,0')
    $a.PublishCue('19,1,3599,900,1,1,1,20,0,0,0,0,0,0,0,0,0,0,0,0,0,0')
    Start-Sleep -Milliseconds 200
    if($a.LatestCue.Serial -ne 32 -or $b.LatestCue.Serial -ne 21 -or $guest.Available -or $server.Available){
        throw 'Accepted invalid, forged or old state, or leaked a cue into gameplay'
    }
    $b.PublishCue('35,3,20,1799,0,1,0,0,0,2,2047,65535,0,0,0,0,0,0,0,0,0,0')
    Wait-Exchange {$a.LatestCue.Serial -eq 35}
    'PASS bounded Arcana rows, selected weapon, host-only acknowledgement, separate shot and rescue messages, role restrictions, ordering, key release and gameplay isolation'
    'PASS local session handshake, UDP owner, closed travel gate, reciprocal status, independent datagrams up to 4096 bytes, unexpected sender rejected'
    Wait-Exchange {$a.CuesStalled -and $b.CuesStalled}
    $a.PublishCue('22,1,3599,900,1,1,1,30,0,0,0,0,1,0,0,0,0,0,0,0,0,0')
    Wait-Exchange {!$a.CuesStalled -and $b.LatestCue.Serial -eq 22}
    if(!$b.CuesStalled){throw 'Repeated acknowledgments counted as new progress'}
    $b.PublishCue('36,3,20,1799,0,1,0,0,0,2,2047,0,0,0,0,0,0,0,0,0,0,0')
    Wait-Exchange {!$b.CuesStalled -and $a.LatestCue.Serial -eq 36}
    'PASS stale command stream detected even with active session pulses. Both directions acknowledged fresh samples.'
    $vote=[guid]::NewGuid()
    $a.Report($vote,8,'Offer')
    Wait-Exchange {$b.LatestPassage.Ballot -eq $vote -and $b.LatestPassage.Action -eq 'Offer'}
    $b.Report($vote,8,'Yes')
    Wait-Exchange {$a.LatestPassage.Serial -eq 1 -and $a.LatestPassage.Site -eq 8}
    foreach($invalid in @(@($b,8,'Depart'),@($a,7,'Checking'),@($a,1048576,'Depart'),@($a,8,'Yes'))){
        try{$invalid[0].Report($vote,$invalid[1],$invalid[2]);throw 'Accepted invalid vote'}
        catch [Management.Automation.MethodInvocationException]{if($_.Exception.InnerException -isnot [InvalidOperationException]){throw}}
    }
    try{$b.Report($vote,8,'Travelling',5);throw 'Premature credit'}
    catch [Management.Automation.MethodInvocationException]{if($_.Exception.InnerException -isnot [InvalidOperationException]){throw}}
    foreach($v in @(@('Travelling',1),@('Returned',-1),@('Complete',100000000))){
        try{$b.Report($vote,8,$v[0],0,$v[1]);throw 'Accepted invalid Witchfire'}
        catch [Management.Automation.MethodInvocationException]{if($_.Exception.InnerException -isnot [InvalidOperationException]){throw}}
    }
    $a.EndGameTraffic()
    $b.EndGameTraffic()
    Send-Sample $guest $b.Port ([byte[]](2,3))
    Send-Sample $server $a.Port ([byte[]](4,5))
    $a.Report($vote,8,'Depart')
    $b.Report($vote,8,'Travelling')
    Wait-Exchange {$b.LatestPassage.Action -eq 'Depart' -and $a.LatestPassage.Action -eq 'Travelling'}
    $a.Report($vote,8,'Returned',7,73)
    $b.Report($vote,8,'Returned',7,73)
    Wait-Exchange {$a.LatestPassage.GuestGold -eq 7 -and $b.LatestPassage.GuestGold -eq 7 -and
                   $a.LatestPassage.GuestFire -eq 73 -and $b.LatestPassage.GuestFire -eq 73}
    Start-Sleep -Milliseconds 300
    if($guest.Available -or $server.Available -or $a.Failure -or $b.Failure){throw 'Game traffic remained open after exit'}
    'PASS validated extraction messages, independent control channel and retired Village sockets'
    $b.Publish(4,-4321,259,256)
    $deadline=[Diagnostics.Stopwatch]::StartNew()
    while(!$a.Failure -and $deadline.Elapsed.TotalSeconds -lt 3){Start-Sleep -Milliseconds 25}
    if($a.Failure -notlike 'Active Village identity changed*' -or $a.Peer.Self -ne 257){throw 'Accepted a changed guest in an active visit'}
    'PASS changed partner IDs cannot resume the same visit'
}finally{
    foreach($item in $a,$b,$server,$guest,$extra){if($item){$item.Dispose()}}
}
