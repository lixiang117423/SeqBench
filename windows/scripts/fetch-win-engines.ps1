# Stage official Windows x64 bioinformatics binaries into Tauri bundle resources
# Usage: powershell -ExecutionPolicy Bypass -File scripts/fetch-win-engines.ps1
$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Root = Split-Path -Parent $PSScriptRoot
$BinDir = Join-Path $Root "apps\desktop\src-tauri\resources\engines\bin"
$Scratch = Join-Path $env:USERPROFILE "tmp\seqbench\win_engines_stage"
New-Item -ItemType Directory -Force -Path $BinDir, $Scratch | Out-Null

$GhHeaders = @{ "User-Agent" = "SeqBench-CI" }
if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_TOKEN)) {
    $GhHeaders["Authorization"] = "Bearer $($env:GITHUB_TOKEN)"
}

function Invoke-DownloadWithRetry {
    param(
        [Parameter(Mandatory = $true)][string]$Uri,
        [Parameter(Mandatory = $true)][string]$OutFile,
        [hashtable]$Headers = @{ "User-Agent" = "SeqBench-CI" },
        [int]$MaxAttempts = 3
    )
    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        try {
            Invoke-WebRequest -Uri $Uri -OutFile $OutFile -Headers $Headers -TimeoutSec 120
            return
        } catch {
            if ($attempt -eq $MaxAttempts) {
                throw
            }
            Write-Warning "Download attempt $attempt failed for $Uri : $_"
            Start-Sleep -Seconds (3 * $attempt)
        }
    }
}

Write-Host "== Staging Windows x64 engines into $BinDir =="

# 1. MUSCLE 5 (Windows x64, required)
$muscleUrl = "https://github.com/rcedgar/muscle/releases/download/v5.3/muscle-win64.v5.3.exe"
Invoke-DownloadWithRetry -Uri $muscleUrl -OutFile (Join-Path $BinDir "muscle.exe") -Headers $GhHeaders

# 2. IQ-TREE 2/3 (Windows x64, required)
$iqRel = Invoke-RestMethod -Uri "https://api.github.com/repos/iqtree/iqtree3/releases/latest" -Headers $GhHeaders -TimeoutSec 60
$iqAsset = $iqRel.assets | Where-Object { $_.name -match "Windows\.zip$" } | Select-Object -First 1
if (-not $iqAsset) {
    throw "No Windows.zip asset found in iqtree/iqtree3 latest release."
}
$iqZip = Join-Path $Scratch "iqtree-win.zip"
Invoke-DownloadWithRetry -Uri $iqAsset.browser_download_url -OutFile $iqZip -Headers $GhHeaders
Expand-Archive -Path $iqZip -DestinationPath (Join-Path $Scratch "iqtree") -Force
$iqExe = Get-ChildItem -Path (Join-Path $Scratch "iqtree") -Recurse -Filter "iqtree*.exe" | Select-Object -First 1
if (-not $iqExe) {
    throw "iqtree*.exe not found inside extracted archive."
}
Copy-Item -Force $iqExe.FullName (Join-Path $BinDir "iqtree3.exe")

# 3. FastTree 2.1.11 (Windows x64 Double Precision, best-effort external mirror)
try {
    $fastTreeUrl = "http://www.microbesonline.org/fasttree/FastTreeDbl.exe"
    Invoke-DownloadWithRetry -Uri $fastTreeUrl -OutFile (Join-Path $BinDir "FastTree.exe")
} catch {
    Write-Warning "FastTree download skipped: $_"
}

# 4. Clustal Omega (Windows x64, best-effort external mirror)
$coZip = Join-Path $Scratch "clustalo-win.zip"
try {
    Invoke-DownloadWithRetry -Uri "http://www.clustal.org/omega/clustal-omega-1.2.2-win64.zip" -OutFile $coZip
    Expand-Archive -Path $coZip -DestinationPath (Join-Path $Scratch "clustalo") -Force
    $coDir = Get-ChildItem -Path (Join-Path $Scratch "clustalo") -Recurse -Filter "clustalo.exe" | Select-Object -First 1
    if ($coDir) {
        Copy-Item -Force (Join-Path $coDir.DirectoryName "*.exe") $BinDir
        Copy-Item -Force (Join-Path $coDir.DirectoryName "*.dll") $BinDir -ErrorAction SilentlyContinue
    }
} catch {
    Write-Warning "Clustal Omega download skipped: $_"
}

# Optional: NCBI BLAST+ / HMMER are NOT downloaded here. SeqBench auto-detects
# externally installed blastn (in the BLAST+ bin/ dir) and hmmsearch (in the
# HMMER bin/ dir) via ToolPaths.blast_bin_dir / ToolPaths.hmmer_bin_dir.
# Install them manually and point SeqBench at their bin/ directories:
#   - BLAST+: https://ftp.ncbi.nlm.nih.gov/blast/executables/blast+/LATEST/
#   - HMMER:  http://hmmer.org/download.html

Write-Host "== Staged Windows engines =="
Get-ChildItem $BinDir | Format-Table Name, Length
