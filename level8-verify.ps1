$ErrorActionPreference = 'Stop'
$balancer = 'http://89.169.158.78/'
$jump = 'na_biceps@84.201.134.78'
$backend = 'ubuntu@10.67.230.231'
$identity = Join-Path $env:USERPROFILE '.ssh\id_ed25519'
$sshOptions = @('-o','ConnectTimeout=8','-o','HostKeyAlgorithms=ssh-ed25519','-i',$identity)

function Get-BackendCounts {
    $replies = 1..16 | ForEach-Object {
        curl.exe -fsS --max-time 4 $balancer
        if ($LASTEXITCODE) { throw 'HTTP request to the load balancer failed.' }
    }
    $replies | Group-Object | ForEach-Object { Write-Host ("{0}  {1}" -f $_.Count, $_.Name) }
    return $replies
}

Write-Host "1. Load balancer before stopping the service"
$before = Get-BackendCounts
if ('Hello from hw4-web-67a' -notin $before -or 'Hello from hw4-web-67b' -notin $before) {
    throw 'Both backends must respond before the failover check.'
}

Write-Host "2. Direct requests from hv4-wm-67 to the backends"
ssh @sshOptions $jump 'hostname; for address in 10.67.230.231 10.67.228.229; do echo "Direct HTTP to $address:8080"; curl -sS --max-time 3 "http://$address:8080/" >/dev/null; rc=$?; echo "curl exit code: $rc"; test "$rc" -eq 28 || exit 1; done'
if ($LASTEXITCODE) { throw 'The direct-access check did not show a timeout for both targets.' }

Write-Host '3. Stop hw4-web on hw4-web-67a'
ssh @sshOptions -J $jump $backend 'sudo systemctl stop hw4-web && (systemctl is-active hw4-web || true)'
if ($LASTEXITCODE) { throw 'The service stop command failed.' }
try {
    Start-Sleep -Seconds 20
    Write-Host '4. Load balancer after health checks'
    $after = Get-BackendCounts
    if ('Hello from hw4-web-67a' -in $after -or 'Hello from hw4-web-67b' -notin $after) {
        throw 'Failover was not confirmed.'
    }
} finally {
    ssh @sshOptions -J $jump $backend 'sudo systemctl start hw4-web && systemctl is-active hw4-web'
    if ($LASTEXITCODE) { throw 'Could not restore the web service.' }
}