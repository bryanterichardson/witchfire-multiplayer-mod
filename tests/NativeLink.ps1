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
    $a,$b=[WitchfireCoop.NativeLink]::LocalPair($port)
    $a.Attach($PID)
    $b.Attach($PID)
    Wait-Exchange {$a.Peer.Phase -eq 1 -and $b.Peer.Phase -eq 1}
    $a.Publish(2)
    $b.Publish(2)
    Send-Sample $guest $b.Port ([byte[]](1,2))
    Start-Sleep -Milliseconds 350
    if($server.Available -or $b.Sent){throw 'Forwarding during Base'}
    $a.Publish(3,-4321)
    Wait-Exchange {$b.Peer.Phase -eq 3 -and $b.Peer.Seed -eq -4321 -and $a.Peer.Phase -eq 2}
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
    $a.PublishCue('21,1,3599,900,1,1,1,30,0,0,0,0')
    $b.PublishCue('32,3,20,1799,0,1,0,0,1,1,0,0')
    Wait-Exchange {$a.LatestCue.Serial -eq 32 -and $b.LatestCue.Serial -eq 21}
    $b.PublishCue('33,3,20,1799,0,1,1,100,0,1,0,0')
    $b.PublishCue('34,3,3600,1799,0,1,0,0,0,1,0,0')
    $a.PublishCue('23,1,3599,900,1,1,1,20,0,0,0,1')
    $b.PublishCue('39,3,20,1799,0,1,0,0,0,2,2048,0')
    $b.PublishCue('40,3,20,1799,0,1,0,0,0,2,1,65536')
    $a.PublishCue('19,1,3599,900,1,1,1,20,0,0,0,0')
    Start-Sleep -Milliseconds 200
    if($a.LatestCue.Serial -ne 32 -or $b.LatestCue.Serial -ne 21 -or $guest.Available -or $server.Available){
        throw 'Accepted invalid, forged or old state, or leaked a cue into gameplay'
    }
    $b.PublishCue('35,3,20,1799,0,1,0,0,0,2,2047,65535')
    Wait-Exchange {$a.LatestCue.Serial -eq 35}
    'PASS separate shot and rescue messages, role restrictions, ordering, key release and gameplay isolation'
    'PASS local session handshake, UDP owner, closed travel gate, reciprocal status, independent datagrams up to 4096 bytes, unexpected sender rejected'
}finally{
    foreach($item in $a,$b,$server,$guest,$extra){if($item){$item.Dispose()}}
}
