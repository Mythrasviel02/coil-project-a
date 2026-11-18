# COIL Project A, task 12: 100 pings through the VPN to the EC2 instance (10.8.0.1).
# Works in Windows PowerShell 5.1 and PowerShell 7, in any Windows language. WireGuard must be ON.
# Usage, in the repository folder:
#   powershell -ExecutionPolicy Bypass -File scripts\vpn-ping.ps1 -Country Poland -Connection home-wifi
param(
  [Parameter(Mandatory = $true)][string]$Country,
  [Parameter(Mandatory = $true)][string]$Connection,
  [int]$Count = 100
)
$ErrorActionPreference = 'Stop'
$inv = [System.Globalization.CultureInfo]::InvariantCulture
$target = '10.8.0.1'
$out = 'delay-tests\vpn-delay.csv'
$raw = 'delay-tests\raw'
New-Item -ItemType Directory -Force -Path $raw | Out-Null
if (-not (Test-Path $out)) { 'date,time,country,connection,median_ms,samples' | Out-File -FilePath $out -Encoding ascii }
$now = Get-Date
$day = $now.ToString('yyyy-MM-dd', $inv); $hm = $now.ToString('HH:mm', $inv); $stamp = $now.ToString('yyyy-MM-dd_HHmm', $inv)
Write-Host "Pinging $target through the VPN $Count times, about $Count seconds..."
$replies = @(Test-Connection -ComputerName $target -Count $Count -ErrorAction SilentlyContinue)
$times = @()
foreach ($r in $replies) {
  if ($r.PSObject.Properties['Latency']) { if ([string]$r.Status -eq 'Success') { $times += [double]$r.Latency } }
  elseif ($null -ne $r.ResponseTime -and $r.StatusCode -eq 0) { $times += [double]$r.ResponseTime }
}
$n = $times.Count
if ($n -eq 0) { Write-Host 'No replies. Is WireGuard on, and is the instance running (00:00 to 19:00 Polish time)? Nothing saved.'; exit 1 }
$file = Join-Path $raw ("vpn_{0}_{1}.txt" -f $Country, $stamp)
@("target=$target date=$day time=$hm sent=$Count replies=$n") + ($times | ForEach-Object { $_.ToString('0.0', $inv) }) | Out-File -FilePath $file -Encoding ascii
$sorted = @($times | Sort-Object)
if ($n % 2 -eq 1) { $median = [double]$sorted[[int](($n - 1) / 2)] }
else { $median = ([double]$sorted[[int]($n / 2) - 1] + [double]$sorted[[int]($n / 2)]) / 2 }
$med = $median.ToString('0.0', $inv)
"$day,$hm,$Country,$Connection,$med,$n" | Add-Content -Path $out -Encoding ascii
Write-Host "Median $med ms, $n of $Count replies. Saved to $out"
