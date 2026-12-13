param([Parameter(Mandatory=$true)][string]$Executable,[switch]$Beta)
$ErrorActionPreference='Stop'
$build=1000+([int]$env:GITHUB_RUN_NUMBER)*10+([int]$env:GITHUB_RUN_ATTEMPT)
$sourceVersion=(Get-Content pubspec.yaml | Where-Object { $_ -match '^version:\s*' } | Select-Object -First 1)
if ($env:BFCLASH_WINDOWS_USE_CANDIDATE_BUILD -eq 'true') {
  if ($sourceVersion -notmatch '^version:\s*\d+\.\d+\.\d+(?:-beta\.\d+)?\+(\d+)\s*$') { throw 'Invalid candidate build number' }
  $build = [int]$Matches[1]
}
$info=[Diagnostics.FileVersionInfo]::GetVersionInfo((Resolve-Path $Executable))
if($info.FilePrivatePart -ne $build){throw "Packaged build number is wrong: $($info.FilePrivatePart), expected $build"}
$betaNumber=$build
if($sourceVersion -match '^version:\s*\d+\.\d+\.\d+-beta\.(\d+)(?:\+\d+)?\s*$'){$betaNumber=[int]$Matches[1]}
if($Beta -and $info.ProductVersion -notmatch "-beta\.$betaNumber(?:\+|$)"){throw "Packaged beta version is wrong: $($info.ProductVersion)"}
if(!$Beta -and $info.ProductVersion -match '-beta'){throw 'Stable package contains beta version'}
Write-Output ("Packaged Windows version verified: "+$info.ProductVersion)

$payload = Join-Path (Split-Path (Resolve-Path $Executable)) 'data\app.so'
$channel = if ($Beta) { 'pre|true' } else { 'stable|false' }
$bytes = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($payload))
$markers = [regex]::Matches($bytes, 'BFCLASH_CHANNEL_V1\|[a-z]*\|[a-z]*\|END')
if (!$markers.Count) { throw 'Missing compiled BFClash channel' }
foreach ($marker in $markers) {
  if ($marker.Value -cne "BFCLASH_CHANNEL_V1|$channel|END") { throw 'Wrong compiled BFClash channel' }
}
