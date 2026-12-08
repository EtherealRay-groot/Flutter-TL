<#
.SYNOPSIS
  从 GitHub Actions 构建产物里取回 iOS IPA。

.DESCRIPTION
  builder 的下载器走 Go 的 DNS 解析，本机（多网卡 + VPN）会间歇性报
  "lookup productionresultssaNN.blob.core.windows.net: no such host"。
  本脚本改用 GitHub API + curl 断点续传，失败自动重试，供 `builder ios upload`
  之前的取包步骤使用。

.EXAMPLE
  .\scripts\get-ipa.ps1 -RunId 48008799653

.EXAMPLE
  .\scripts\get-ipa.ps1 -RunId 48008799653 -DryRun
#>
param(
  [Parameter(Mandatory = $true)][string]$RunId,
  [string]$Repo = "EtherealRay-groot/Flutter-TL",
  [string]$OutDir = "dist",
  [switch]$DryRun
)

$ErrorActionPreference = "Stop"

function Get-GitHubToken {
  $file = Join-Path $env:APPDATA "ios-builder\token"
  if (Test-Path $file) { return (Get-Content $file -Raw).Trim() }
  $c = "protocol=https`nhost=github.com`n`n" | git credential fill 2>$null
  $pw = ($c | Select-String '^password=').Line -replace '^password=', ''
  if ($pw) { return $pw }
  throw "找不到 GitHub token：先运行 builder auth github，或写 %APPDATA%\ios-builder\token"
}

$token = Get-GitHubToken
$headers = @{ Authorization = "token $token"; "User-Agent" = "dsh" }
$artifacts = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/actions/runs/$RunId/artifacts" -Headers $headers -TimeoutSec 60
$artifact = $artifacts.artifacts | Where-Object { $_.name -eq "ipa" } | Select-Object -First 1
if (-not $artifact) { throw "run $RunId 里没有名为 ipa 的产物（构建可能失败或未签名）" }
"artifact: {0}  {1:N1} MB" -f $artifact.name, ($artifact.size_in_bytes / 1MB)

if ($DryRun) {
  "download_url: $($artifact.archive_download_url)"
  return
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$zip = Join-Path $OutDir "ipa-$RunId.zip"
if (Test-Path $zip) { "发现未完成的下载，断点续传: $zip" }

for ($i = 1; $i -le 20; $i++) {
  $have = 0
  if (Test-Path $zip) { $have = (Get-Item $zip).Length }
  if ($have -ge $artifact.size_in_bytes) { break }
  "attempt {0}: {1:N1} / {2:N1} MB" -f $i, ($have / 1MB), ($artifact.size_in_bytes / 1MB)
  & curl.exe -sSL --max-time 300 -C - -H "Authorization: token $token" -H "User-Agent: dsh" -o $zip $artifact.archive_download_url 2>&1 | Out-Null
  Start-Sleep -Seconds 3
}
if (-not (Test-Path $zip) -or (Get-Item $zip).Length -lt $artifact.size_in_bytes) {
  throw "下载未完成（网络/DNS 抖动）；重跑同一命令会断点续传"
}

$extract = Join-Path $OutDir "ipa-$RunId"
if (Test-Path $extract) { Remove-Item $extract -Recurse -Force }
Expand-Archive -Path $zip -DestinationPath $extract -Force
$inner = Get-ChildItem $extract -Recurse -Filter *.ipa | Select-Object -First 1
if (-not $inner) { throw "压缩包里没有 .ipa" }

$final = Join-Path $OutDir "TL-$RunId.ipa"
Copy-Item $inner.FullName $final -Force
"IPA: {0}  {1:N1} MB" -f (Resolve-Path $final), ((Get-Item $final).Length / 1MB)
"下一步: builder ios upload --ipa `"$final`" --wait"
