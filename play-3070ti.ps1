[CmdletBinding()]
param(
    [ValidateSet('series-s', 'series-x')]
    [string]$Console = 'series-s',
    [ValidateSet('diag', 'release')]
    [string]$Build = 'release',
    [ValidateSet('1440', '1080to1440', '4k')]
    [string]$Res = '1440',
    [ValidateSet('off', 'dlaa', 'quality', 'balanced', 'performance', 'ultraperformance')]
    [string]$Dlss = 'quality',
    [int]$MaxTexDim = 1024,
    [switch]$NoAggressiveEvict,
    [string]$LeaveOut = '02384a60fda6f2d0,731a39171b568298',
    [switch]$Safe,
    [switch]$RayTracing,
    [switch]$Windowed,
    [switch]$NoPanel,
    [switch]$ShaderOpt,
    [string]$DisplayMode = '3840x2160',
    [switch]$WarmShaders,
    [switch]$WarmPipelines,
    [switch]$NoLog,
    [string]$LogLevel = 'info',
    [string]$DiagLog = '',
    [string]$GameExe = 'D:\Games\GTA6.Xbox.v1.0.2.1-CYBERLEEK\game_scarlett_master.exe',
    [hashtable]$More = @{}
)

$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

$victory = Join-Path $PSScriptRoot "target\$Build\victory.exe"
if (-not (Test-Path $victory)) {
    if ($Build -eq 'diag') {
        throw "Diagnostic binary not found at $victory. Run: cargo build --locked --profile diag -p victory --features diagnostics"
    }
    throw "Release binary not found at $victory. Run: cargo build --release --locked -p victory"
}

if (-not (Test-Path $GameExe)) {
    throw "Game executable not found at $GameExe"
}

# Settings tuned from TaynanGT/Vice-Tay RTX 4090 defaults + RTX 3070 Ti (8 GB VRAM) limits.
$settings = @{
    VICTORY_TEXTURE_NO_WAIT          = '1'
    VICTORY_RELAY                    = '1'
    VICTORY_WIDE_BACK                = '1'
    VICTORY_CARD_REHASH_RUNS         = '1'
    VICTORY_JOIN_COPIES              = '1'
    VICTORY_INDIRECT_WINDOW          = '1'
    VICTORY_RELAY_COPY               = '1'
    VICTORY_CARD_STEPS               = '2'
    VICTORY_TITLE_PRIORITIES         = '0'
    VICTORY_SHOW_AFTER               = '1'
    VICTORY_D3D12_DRED               = 'light'
    VICTORY_SKIP_PIPELINES           = 'none'
    VICTORY_PIPELINE_BOOK            = '1'
    VICTORY_THIN_THREADS             = '12'
    VICTORY_UNDER_THREADS            = '8'
    VICTORY_LAND_THREADS             = '6'
    # RTX 3070 Ti 8 GB VRAM + Split-Memory RAM savings (verified in Vice-Tay):
    # Note: keep VICTORY_LEVELS_ON_DEMAND off so VICTORY_HELD_LEVELS=1 stays active
    # across ALL texture sizes (~1.2-1.6 GB instead of ~6.5 GB).
    VICTORY_HELD_LEVELS              = '1'
    VICTORY_IDLE_LISTS               = '256'
    VICTORY_RIPE_BLOCKS              = '2'
    VICTORY_TEXTURE_ROOM_PERCENT     = '84'
    # Disable Belobug's synchronous MakeResident/Aside-fence stalls (~19s) and return
    # freed VRAM immediately on 8 GB RTX 3070 Ti.
    VICTORY_WAIT_RESIDENT            = '0'
    VICTORY_KEEP_FREED               = '0'
    VICTORY_CARD_BUFFERS_MIN_MB      = '1'
    VICTORY_CARD_BUFFERS_MB          = '768'
    VICTORY_CARD_ROOM_FOR_TARGETS_MB = '1280'
    VICTORY_WINDOW_KB                = '512'
    VICTORY_WINDOW_TAILS             = '1'
    VICTORY_WINDOWS_BAR_MB           = '512'
    VICTORY_COPY_BESIDE              = '1'
    VICTORY_STORE_BESIDE             = '1'
    VICTORY_WC_NO_BACK               = '0'
    VICTORY_WC_NO_BACK_MIN_KB        = '1024'
    VICTORY_SYNC_FINE                = '1'
    VICTORY_HEAP_SYNC_FIRST          = '1'
    VICTORY_EARLY_DEPTH              = '1'
    VICTORY_FRAME_INTERVAL_MS        = '1'
    VICTORY_AMBIENT                  = '1'
    VICTORY_AMBIENT_AIR              = '1.5'
    VICTORY_DSP_PASSTHROUGH          = '4.0'
    VICTORY_SHADER_OPT               = '127'
    # Scope wave-wide fallback to the 2 good shaders; the 2 water tiled light shaders
    # (5dc3b25986622949, 6f225b641c5b0708) are left out on 32-lane NVIDIA to avoid dark water blocks.
    VICTORY_WAVE_WIDE_ONLY           = '369cbe906ea72764,2cc4c197ee29e291'
}

if (-not $NoPanel) {
    $settings.VICTORY_PANEL = '1'
}
if ($LogLevel) {
    $settings.VICTORY_LOG = $LogLevel
}
if ($ShaderOpt) {
    $settings.VICTORY_SHADER_OPT = '127'
}

if ($Safe) {
    $settings.VICTORY_UNDER_WIDE = '0'
    $settings.VICTORY_LAND_ECHO = '0'
} else {
    # Port 1 (VICTORY_PORT_CONSTANTS) requires Port 5 (VICTORY_PORT_CBV / AMD 4M heap);
    # without Port 5 on NVIDIA, Port 1 blocks card_steps (forcing 40ms/frame GPU settles)
    # and moves the 174 MB constants heap from GDDR6X over PCIe (~5 GB/s to 55-91 ms GPU).
    $settings.VICTORY_PORT_DESCRIPTORS = '1'
    $settings.VICTORY_PORT_GUARD = '1'
    $settings.VICTORY_PORT_JOURNAL = '1'
    $settings.VICTORY_MAP_THREADS = 'auto'
    $settings.VICTORY_PLACED_ORDER = '1'
    $settings.VICTORY_THIN = '1'
    $settings.VICTORY_JOIN_PARTS = '16'
    $settings.VICTORY_JOIN_LISTS = '96'
    $settings.VICTORY_UPLOAD_AHEAD = '1'
    $settings.VICTORY_INDIRECT_BATCH = '2'
}

if ($RayTracing) {
    $settings.VICTORY_BVH_BUILDER = '1'
}
if (-not $Windowed) {
    $settings.VICTORY_FULLSCREEN = '1'
}
if ($DisplayMode) {
    $settings.VICTORY_DISPLAY_MODE = $DisplayMode
}
if ($Console -eq 'series-x') {
    if ($Res -eq '1440') { $settings.VICTORY_NATIVE_1440P = '1' }
    elseif ($Res -eq '1080to1440') { $settings.VICTORY_RENDER_1080P = '1' }
}
$dlssModeFile = 'D:\Games\Vice-Tay-Data\dlss_mode.txt'
$validDlss = @('off', 'dlaa', 'quality', 'balanced', 'performance', 'ultraperformance')
if (-not $PSBoundParameters.ContainsKey('Dlss') -and (Test-Path $dlssModeFile)) {
    $savedDlss = (Get-Content $dlssModeFile -Raw).Trim().ToLowerInvariant()
    if ($savedDlss -in $validDlss) {
        $Dlss = $savedDlss
    }
}
if ($Console -eq 'series-s' -and $Dlss -eq 'dlaa') {
    Write-Host "Series S render-target heap overflows at 1080p internal scene (dlaa); using 'quality' (720p -> 1080p DLSS)."
    $Dlss = 'quality'
}
$settings.VICTORY_DLSS_MODE_FILE = $dlssModeFile
if ($Dlss -ne 'off') {
    $sl = if ($env:VICTORY_STREAMLINE_DIR) { $env:VICTORY_STREAMLINE_DIR } else { 'D:\Games\Victory-Nvidia\nvidia-sdk\Streamline\bin\x64' }
    if (Test-Path (Join-Path $sl 'sl.interposer.dll')) {
        $settings.VICTORY_DLSS = '1'
        $settings.VICTORY_DLSS_MODE = $Dlss
        $settings.VICTORY_STREAMLINE_DIR = $sl
    } else {
        Write-Host "DLSS skipped: sl.interposer.dll not found at $sl"
    }
}
if ($MaxTexDim -gt 0) {
    $settings.VICTORY_TEXTURE_MAX_DIM = "$MaxTexDim"
}
if (-not $NoAggressiveEvict) {
    $settings.VICTORY_TEXTURE_KEEP = 'aggressive'
}
if ($LeaveOut) {
    $settings.VICTORY_LEAVE_OUT = $LeaveOut
}
foreach ($k in $More.Keys) {
    $settings[$k] = $More[$k]
}

# Clear stale VICTORY_* vars (keeping path overrides intact).
$keep = 'VICTORY_CONFIG', 'VICTORY_GAME_DIR', 'VICTORY_CACHE_DIR', 'VICTORY_DATA_DIR', 'VICTORY_STREAMLINE_DIR'
Get-ChildItem Env:VICTORY_* | Where-Object { $_.Name -notin $keep } | ForEach-Object { Remove-Item "Env:$($_.Name)" }
foreach ($k in $settings.Keys) {
    Set-Item "Env:$k" $settings[$k]
}

$GameExe = (Resolve-Path $GameExe).Path

if ($WarmShaders) {
    $gameDir = Split-Path -Parent $GameExe
    $shadersRpf = Join-Path $gameDir 'shaders.rpf'
    Write-Host "Pre-translating shaders (v2 translator) via $victory shaders..."
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $victory shaders $shadersRpf --jobs 24
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($code -ne 0) {
        throw "Shader pre-translation failed with exit code $code"
    }
}

if ($WarmPipelines) {
    Write-Host "Warming previously drawn host pipelines via $victory warm --used..."
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $victory warm --used
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($code -ne 0) {
        throw "Pipeline warm-up failed with exit code $code"
    }
}

$logPath = if ($NoLog) {
    ''
} elseif ($DiagLog) {
    $DiagLog
} elseif ($Build -eq 'diag') {
    'D:\Games\Vice-Tay-Data\diag_latest.log'
} else {
    'D:\Games\Vice-Tay-Data\release_latest.log'
}

Write-Host "Launching Vice-Tay [$Build / $Console / $DisplayMode$(if ($Safe) { ' / Safe' })$(if ($Windowed) { ' / Windowed' })] via $victory"
$ErrorActionPreference = 'Continue'
if ($logPath) {
    $logDir = Split-Path -Parent $logPath
    if ($logDir -and -not (Test-Path $logDir)) {
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }
    $env:NO_COLOR = '1'
    Write-Host "Capturing log to $logPath"
    & $victory run $GameExe --console $Console --execute 2>&1 | ForEach-Object { "$_" } | Tee-Object -FilePath $logPath
    exit $LASTEXITCODE
} else {
    & $victory run $GameExe --console $Console --execute
    exit $LASTEXITCODE
}
