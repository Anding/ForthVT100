[CmdletBinding()]
param(
    [string]$Controller = (Join-Path $PSScriptRoot '..\..\VFXForth\Tools\VFXControl.ps1'),
    [switch]$ImagingVocabulary
)

$ErrorActionPreference = 'Stop'
$session = 'tab5-test-' + $PID
$job = Start-Job -ScriptBlock {
    $ErrorActionPreference = 'Stop'
    function Read-Bytes($Stream, [int]$Count) {
        $bytes = [byte[]]::new($Count)
        $offset = 0
        while ($offset -lt $Count) {
            $read = $Stream.Read($bytes, $offset, $Count - $offset)
            if ($read -eq 0) { throw 'Forth closed the test connection early.' }
            $offset += $read
        }
        return ,$bytes
    }
    function Read-Packet($Stream) {
        $header = Read-Bytes $Stream 20
        if ([Text.Encoding]::ASCII.GetString($header, 0, 4) -ne 'AIPV' -or
            [BitConverter]::ToUInt16($header, 4) -ne 1) { throw 'Invalid AIPV header.' }
        $size = [BitConverter]::ToUInt32($header, 12)
        if ($size -gt 4096) { throw 'Oversized test packet.' }
        $payload = Read-Bytes $Stream $size
        return @{ Kind = [BitConverter]::ToUInt16($header, 6); Bytes = $payload }
    }
    function Send-Key($Stream, [uint64]$Generation, [byte]$Key) {
        $bytes = [byte[]]::new(29)
        [Text.Encoding]::ASCII.GetBytes('AIPV').CopyTo($bytes, 0)
        [BitConverter]::GetBytes([uint16]1).CopyTo($bytes, 4)
        [BitConverter]::GetBytes([uint16]6).CopyTo($bytes, 6)
        [BitConverter]::GetBytes([uint32]9).CopyTo($bytes, 12)
        [BitConverter]::GetBytes($Generation).CopyTo($bytes, 20)
        $bytes[28] = $Key
        # Deliberately split both header and payload across separate TCP writes.
        foreach ($part in @(@(0, 3), @(3, 18), @(21, 8))) {
            $Stream.Write($bytes, $part[0], $part[1])
            Start-Sleep -Milliseconds 15
        }
    }
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    Write-Output $listener.LocalEndpoint.Port
    $client = $null
    try {
        $accept = $listener.AcceptTcpClientAsync()
        if (-not $accept.Wait(20000)) { throw 'Forth did not connect.' }
        $client = $accept.Result
        $stream = $client.GetStream()
        $stream.ReadTimeout = 15000
        $generation = [uint64]0
        $firstGeneration = [uint64]0
        $keys = [Collections.Generic.List[byte]]::new()
        $telegrams = [Collections.Generic.List[string]]::new()
        $commits = 0
        while ($true) {
            $packet = Read-Packet $stream
            switch ($packet.Kind) {
                0x104 {
                    $text = [Text.Encoding]::UTF8.GetString($packet.Bytes)
                    if ($text.Contains("`r")) { throw 'Telegram contains an unnormalized CR.' }
                    $telegrams.Add($text)
                    if ($text -eq 'Confirm locking screws.') {
                        Send-Key $stream $generation ([byte][char]'C')
                    } elseif ($text -eq 'Test finished.') {
                        $grid = "Adjust tilt:`n-0.25 | +0.25`n------+------`n-0.25 | +0.25`nC - confirmed; L - limit reached; X - exit"
                        if ($commits -ne 3 -or $telegrams.Count -ne 4 -or
                            $telegrams[0] -ne $grid -or $telegrams[1] -ne "Before`nAfter") {
                            throw 'Unexpected layout/telegram count.'
                        }
                        Write-Output 'TAB5 loopback protocol passed.'
                        return
                    }
                }
                0x105 {
                    $generation = [BitConverter]::ToUInt64($packet.Bytes, 0)
                    $keys.Clear()
                }
                0x106 {
                    $keys.Add($packet.Bytes[0])
                    $label = [Text.Encoding]::UTF8.GetString(
                        $packet.Bytes, 1, $packet.Bytes.Length - 1)
                    if ($label -notin @('Continue', 'Cancel', 'Stop')) {
                        throw "Unexpected button label: $label"
                    }
                }
                0x107 {
                    $commits++
                    if ($packet.Bytes.Length -ne 0) { throw 'Commit payload must be empty.' }
                    if ($commits -eq 1 -and $keys.Count -ne 0) { throw 'Initial layout not empty.' }
                    if ($commits -eq 2) {
                        if ($keys.Count -ne 2) { throw 'Missing response buttons.' }
                        $firstGeneration = $generation
                    }
                    if ($commits -eq 3) {
                        if ($keys.Count -ne 1) { throw 'Replacement layout not atomic.' }
                        Send-Key $stream $firstGeneration ([byte][char]'C')
                        Send-Key $stream $generation ([byte][char]'?')
                        Send-Key $stream $generation ([byte][char]'X')
                    }
                }
                default { throw "Unexpected AIPV message: $($packet.Kind)" }
            }
        }
    } finally {
        if ($client) { $client.Dispose() }
        $listener.Stop()
    }
}

$started = $false
try {
    $deadline = [DateTime]::UtcNow.AddSeconds(15)
    do {
        $port = @(Receive-Job $job -Keep | Where-Object { $_ -is [int] }) | Select-Object -First 1
        if ($port) { break }
        if ($job.State -eq 'Failed' -or [DateTime]::UtcNow -gt $deadline) {
            throw 'Test listener did not start.'
        }
        Start-Sleep -Milliseconds 50
    } while ($true)
    $root = Split-Path $PSScriptRoot -Parent
    & $Controller Start -Session $session -WorkingDirectory $root
    if ($LASTEXITCODE -ne 0) { throw 'VFX test host did not start.' }
    $started = $true
    if ($ImagingVocabulary) {
        & $Controller Send -Session $session 'NEED AstroImagingInForth'
        if ($LASTEXITCODE -ne 0) { throw 'Imaging vocabulary did not load.' }
    }
    $loadAdapter = if ($ImagingVocabulary) { '' } else { "s`" $root\Tab5Terminal.f`" included " }
    & $Controller Send -Session $session "${loadAdapter}$port -> Tab5.port"
    if ($LASTEXITCODE -ne 0) { throw 'Adapter did not load.' }
    & $Controller Test -Session $session (Join-Path $PSScriptRoot 'Tab5Connection.f') -TestTimeoutSeconds 30
    if ($LASTEXITCODE -ne 0) { throw 'Forth TAB5 connection regression failed.' }
    $null = Wait-Job $job -Timeout 5
    if ($job.State -ne 'Completed') { throw 'Fake viewer did not finish normally.' }
    Receive-Job $job
} finally {
    if ($started) { & $Controller Stop -Session $session }
    Stop-Job $job
    Remove-Job $job
}
