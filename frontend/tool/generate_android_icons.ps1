<#
.SYNOPSIS
    Generates the branded Android launcher icons and splash logo from
    assets/images/food-rescue-logo.PNG (the same mark used inside the app).

.DESCRIPTION
    Outputs (relative to android/app/src/main/res):
      mipmap-<density>/ic_launcher.png            48/72/96/144/192 px legacy icon
      mipmap-<density>/ic_launcher_round.png      circular legacy icon
      mipmap-<density>/ic_launcher_foreground.png adaptive foreground layer
                                                  (108 dp canvas: amber fill + mark,
                                                  mark sized so it stays inside the
                                                  66 dp adaptive-icon safe zone)
      drawable-<density>/launch_logo.png          112 dp logo for the pre-Android 12
                                                  launch screen (launch_background.xml)

    The adaptive icon background colour lives in values/colors.xml as
    ic_launcher_background and must match the amber printed by this script.

    Re-run after changing the logo:
      cd frontend
      powershell -NoProfile -ExecutionPolicy Bypass -File tool/generate_android_icons.ps1
#>

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$frontendDir = Split-Path -Parent $PSScriptRoot
$sourcePath = Join-Path $frontendDir 'assets\images\food-rescue-logo.PNG'
$resDir = Join-Path $frontendDir 'android\app\src\main\res'

if (-not (Test-Path $sourcePath)) {
    throw "Logo not found: $sourcePath"
}

$src = New-Object System.Drawing.Bitmap($sourcePath)
$srcW = $src.Width
$srcH = $src.Height

# ---------------------------------------------------------------------------
# Measure the mark (white/grey/green artwork) and the amber background.
# ---------------------------------------------------------------------------
function Test-MarkPixel([System.Drawing.Color]$c) {
    if ($c.A -lt 230) { return $false }
    $mx = [Math]::Max($c.R, [Math]::Max($c.G, $c.B))
    $mn = [Math]::Min($c.R, [Math]::Min($c.G, $c.B))
    $isWhiteGrey = (($mx - $mn) -lt 28 -and $c.R -gt 130)
    $isGreen = ($c.G -gt ($c.R + 12) -and $c.G -gt 80)
    return ($isWhiteGrey -or $isGreen)
}

$rowMinX = @{}; $rowMaxX = @{}; $colMinY = @{}; $colMaxY = @{}
for ($y = 0; $y -lt $srcH; $y++) {
    for ($x = 0; $x -lt $srcW; $x++) {
        if (Test-MarkPixel $src.GetPixel($x, $y)) {
            if (-not $rowMinX.ContainsKey($y) -or $x -lt $rowMinX[$y]) { $rowMinX[$y] = $x }
            if (-not $rowMaxX.ContainsKey($y) -or $x -gt $rowMaxX[$y]) { $rowMaxX[$y] = $x }
            if (-not $colMinY.ContainsKey($x) -or $y -lt $colMinY[$x]) { $colMinY[$x] = $y }
            if (-not $colMaxY.ContainsKey($x) -or $y -gt $colMaxY[$x]) { $colMaxY[$x] = $y }
        }
    }
}
$denseRows = @($rowMinX.Keys | Where-Object { ($rowMaxX[$_] - $rowMinX[$_] + 1) -ge 3 } | Sort-Object)
$denseCols = @($colMinY.Keys | Where-Object { ($colMaxY[$_] - $colMinY[$_] + 1) -ge 3 } | Sort-Object)
$markLeft = $denseCols[0]
$markRight = $denseCols[-1]
$markTop = $denseRows[0]
$markBottom = $denseRows[-1]
$markCx = ($markLeft + $markRight) / 2.0
$markCy = ($markTop + $markBottom) / 2.0
$markW = $markRight - $markLeft + 1
$markH = $markBottom - $markTop + 1

# Amber background: average a handful of interior pixels away from the mark.
$samples = @(
    @([int]($srcW * 0.06), [int]($srcH * 0.5)),
    @([int]($srcW * 0.10), [int]($srcH * 0.25)),
    @([int]($srcW * 0.10), [int]($srcH * 0.75)),
    @([int]($srcW * 0.5), [int]($srcH * 0.06)),
    @([int]($srcW * 0.5), [int]($srcH * 0.94))
)
$sumR = 0; $sumG = 0; $sumB = 0
foreach ($s in $samples) {
    $c = $src.GetPixel($s[0], $s[1])
    $sumR += $c.R; $sumG += $c.G; $sumB += $c.B
}
$amber = [System.Drawing.Color]::FromArgb(
    255,
    [int][Math]::Round($sumR / $samples.Count),
    [int][Math]::Round($sumG / $samples.Count),
    [int][Math]::Round($sumB / $samples.Count)
)
$amberHex = '#{0:X2}{1:X2}{2:X2}' -f $amber.R, $amber.G, $amber.B
Write-Host ("Logo {0}x{1}px, mark bbox x {2}..{3}, y {4}..{5} (centre {6:N1},{7:N1})" -f `
    $srcW, $srcH, $markLeft, $markRight, $markTop, $markBottom, $markCx, $markCy)
Write-Host ("Amber background: {0} (use this value for ic_launcher_background in values/colors.xml)" -f $amberHex)

# ---------------------------------------------------------------------------
# Drawing helpers
# ---------------------------------------------------------------------------
function New-Graphics([System.Drawing.Bitmap]$bmp) {
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
    $g.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceOver
    return $g
}

$srcRect = New-Object System.Drawing.RectangleF(0, 0, $srcW, $srcH)

# The mark bounding box padded with solid amber. Cropping to this rectangle and
# drawing it over an amber fill gives a seamless layer with no rounded-square
# edge, which is what the round and adaptive icons need.
$cropPad = 10
$cropLeft = [Math]::Max(0, $markLeft - $cropPad)
$cropTop = [Math]::Max(0, $markTop - $cropPad)
$cropRight = [Math]::Min($srcW - 1, $markRight + $cropPad)
$cropBottom = [Math]::Min($srcH - 1, $markBottom + $cropPad)
$cropW = $cropRight - $cropLeft + 1
$cropH = $cropBottom - $cropTop + 1
$cropRect = New-Object System.Drawing.RectangleF(
    [single]$cropLeft, [single]$cropTop, [single]$cropW, [single]$cropH)
$markInCropX = $markCx - $cropLeft
$markInCropY = $markCy - $cropTop

function Draw-LogoScaled($g, [double]$left, [double]$top, [double]$width) {
    $height = $width * $srcH / $srcW
    $dest = New-Object System.Drawing.RectangleF(
        [single]$left, [single]$top, [single]$width, [single]$height)
    $g.DrawImage($src, $dest, $srcRect, [System.Drawing.GraphicsUnit]::Pixel)
}

# Draws only the cropped mark (amber + artwork) centred at (cx, cy) with the
# artwork itself (not the padded crop) scaled to [markHeight] pixels tall.
function Draw-MarkCrop($g, [double]$markHeight, [double]$cx, [double]$cy) {
    $destH = $markHeight * $cropH / $markH
    $destW = $destH * $cropW / $cropH
    $left = $cx - ($markInCropX / $cropW) * $destW
    $top = $cy - ($markInCropY / $cropH) * $destH
    $dest = New-Object System.Drawing.RectangleF(
        [single]$left, [single]$top, [single]$destW, [single]$destH)
    $g.DrawImage($src, $dest, $cropRect, [System.Drawing.GraphicsUnit]::Pixel)
}

function Save-Canvas([System.Drawing.Bitmap]$bmp, [string]$density, [string]$fileName) {
    $dir = Join-Path $resDir $density
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    $path = Join-Path $dir $fileName
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    Write-Host ("  {0}/{1}  {2}px" -f $density, $fileName, $bmp.Width)
    $bmp.Dispose()
}

# Legacy rounded-square launcher icon (pre-Android 8, and some launchers beyond).
function New-LegacyIcon([int]$size) {
    $bmp = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = New-Graphics $bmp
    $g.Clear([System.Drawing.Color]::Transparent)
    Draw-LogoScaled $g 0 0 $size
    $g.Dispose()
    return $bmp
}

# Circular legacy round icon: amber disc with the mark centred.
function New-RoundIcon([int]$size) {
    $bmp = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = New-Graphics $bmp
    $g.Clear([System.Drawing.Color]::Transparent)
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $path.AddEllipse(0, 0, $size, $size)
    $g.SetClip($path)
    $brush = New-Object System.Drawing.SolidBrush($amber)
    $g.FillRectangle($brush, 0, 0, $size, $size)
    Draw-MarkCrop $g (0.62 * $size) ($size / 2.0) ($size / 2.0)
    $brush.Dispose(); $path.Dispose(); $g.Dispose()
    return $bmp
}

# Adaptive foreground (108 dp canvas): full amber fill + mark scaled to about
# half the canvas height (comfortably inside the 66 dp adaptive-icon safe zone).
function New-AdaptiveForeground([int]$size) {
    $bmp = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = New-Graphics $bmp
    $g.Clear($amber)
    Draw-MarkCrop $g (0.515 * $size) ($size / 2.0) ($size / 2.0)
    $g.Dispose()
    return $bmp
}

# Pre-Android 12 splash logo: the rounded logo on transparency, 112 dp.
function New-SplashLogo([int]$size) {
    return New-LegacyIcon $size
}

# ---------------------------------------------------------------------------
# Generate
# ---------------------------------------------------------------------------
$launcher = @(
    @{ d = 'mipmap-mdpi';    px = 48 },
    @{ d = 'mipmap-hdpi';    px = 72 },
    @{ d = 'mipmap-xhdpi';   px = 96 },
    @{ d = 'mipmap-xxhdpi';  px = 144 },
    @{ d = 'mipmap-xxxhdpi'; px = 192 }
)
$adaptive = @(
    @{ d = 'mipmap-mdpi';    px = 108 },
    @{ d = 'mipmap-hdpi';    px = 162 },
    @{ d = 'mipmap-xhdpi';   px = 216 },
    @{ d = 'mipmap-xxhdpi';  px = 324 },
    @{ d = 'mipmap-xxxhdpi'; px = 432 }
)
$splash = @(
    @{ d = 'drawable-mdpi';    px = 112 },
    @{ d = 'drawable-hdpi';    px = 168 },
    @{ d = 'drawable-xhdpi';   px = 224 },
    @{ d = 'drawable-xxhdpi';  px = 336 },
    @{ d = 'drawable-xxxhdpi'; px = 448 }
)

Write-Host 'Launcher icons:'
foreach ($i in $launcher) {
    $bmp = New-LegacyIcon $i.px
    Save-Canvas $bmp $i.d 'ic_launcher.png'
    $bmp = New-RoundIcon $i.px
    Save-Canvas $bmp $i.d 'ic_launcher_round.png'
}

Write-Host 'Adaptive icon foregrounds:'
foreach ($i in $adaptive) {
    $bmp = New-AdaptiveForeground $i.px
    Save-Canvas $bmp $i.d 'ic_launcher_foreground.png'
}

Write-Host 'Splash logos:'
foreach ($i in $splash) {
    $bmp = New-SplashLogo $i.px
    Save-Canvas $bmp $i.d 'launch_logo.png'
}

$src.Dispose()
Write-Host 'Done.'
