param(
    [string]$OutFbGz = "$PSScriptRoot\..\initramfs\splash.fb.gz",
    [string]$OutPng  = "$PSScriptRoot\..\docs\assets\boot-splash.png",
    [string]$Line1   = "追求源于热爱",
    [string]$Line2   = "极致源于梦想",
    [string]$Meta    = "MEIZU 16s PRO   ·   MAINLINE LINUX 7.4   ·   BY HG-ha"
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing

$W = 1080
$H = 2232

$bmp = New-Object System.Drawing.Bitmap($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppRgb)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
$g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAlias
$g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality

# True AMOLED pure black base
$g.Clear([System.Drawing.Color]::FromArgb(255, 0, 0, 0))

# Whisper-subtle warm charcoal atmospheric radial glow (barely visible ink mist behind typography)
$gp = New-Object System.Drawing.Drawing2D.GraphicsPath
$gp.AddEllipse(140, 560, 800, 920)
$pgb = New-Object System.Drawing.Drawing2D.PathGradientBrush($gp)
$pgb.CenterColor = [System.Drawing.Color]::FromArgb(42, 34, 32, 30)
$pgb.SurroundColors = @([System.Drawing.Color]::FromArgb(0, 0, 0, 0))
$g.FillPath($pgb, $gp)
$pgb.Dispose()
$gp.Dispose()

# Helper to draw cleanly tracked (letter-spaced) centered string
function Draw-TrackedCenter([System.Drawing.Graphics]$gfx, [string]$text, [System.Drawing.Font]$font, [System.Drawing.Brush]$brush, [float]$centerY, [float]$tracking) {
    $chars = $text.ToCharArray()
    $widths = New-Object float[] $chars.Length
    $fmt = [System.Drawing.StringFormat]::GenericTypographic
    $fmt.FormatFlags = $fmt.FormatFlags -bor [System.Drawing.StringFormatFlags]::MeasureTrailingSpaces
    $totalW = 0.0
    $maxH = 0.0
    for ($i = 0; $i -lt $chars.Length; $i++) {
        $sz = $gfx.MeasureString([string]$chars[$i], $font, 1000, $fmt)
        $widths[$i] = $sz.Width
        $totalW += $sz.Width
        if ($i -lt $chars.Length - 1) { $totalW += $tracking }
        if ($sz.Height -gt $maxH) { $maxH = $sz.Height }
    }
    $x = ($W - $totalW) / 2.0
    $y = $centerY - ($maxH / 2.0)
    for ($i = 0; $i -lt $chars.Length; $i++) {
        $gfx.DrawString([string]$chars[$i], $font, $brush, $x, $y, $fmt)
        $x += $widths[$i] + $tracking
    }
    $fmt.Dispose()
}

# Authentic minimal Meizu 16s Pro era architectural wordmark (replaces fake circled-M)
$fontLogo = New-Object System.Drawing.Font("Segoe UI", 34, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
$brLogo = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(238, 236, 235, 230))
Draw-TrackedCenter $g "MEIZU" $fontLogo $brLogo 768 18.0
$fontLogo.Dispose()
$brLogo.Dispose()

$fontModel = New-Object System.Drawing.Font("Segoe UI Light", 17, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
$brModel = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(190, 166, 165, 160))
Draw-TrackedCenter $g "16s  PRO" $fontModel $brModel 812 8.0
$fontModel.Dispose()
$brModel.Dispose()

# Tiny Leica vermilion dot right below the wordmark
$brVerm = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 200, 75, 49))
$g.FillEllipse($brVerm, 536, 858, 8, 8)
$brVerm.Dispose()

# Headline 1: 追求源于热爱 (Noto Serif SC Medium, warm off-white #ECEBE6)
$font1 = New-Object System.Drawing.Font("Noto Serif SC Medium", 34, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
$font1 = New-Object System.Drawing.Font("Noto Serif SC", 66, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
$brInk = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 236, 235, 230))
Draw-TrackedCenter $g $Line1 $font1 $brInk 985 20.0
$font1.Dispose()

# Fine hairline divider between the two verses
$penDiv = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(95, 166, 165, 160), 1.4)
$g.DrawLine($penDiv, 470, 1068, 610, 1068)
$penDiv.Dispose()

# Headline 2: 极致源于梦想 (Noto Serif SC Light / ExtraLight, muted stone #B8B7B1)
$font2 = New-Object System.Drawing.Font("Noto Serif SC Light", 40, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
$brStone = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 184, 183, 177))
Draw-TrackedCenter $g $Line2 $font2 $brStone 1140 22.0
$font2.Dispose()

# Precision progress bar track at y=1560 (animated in-place by initramfs/init!)
$barBg = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 32, 32, 36))
$g.FillRectangle($barBg, 340, 1560, 400, 3)
$barBg.Dispose()

# Subtle vermilion seed mark at start of track for preview PNG only (initramfs overwrites live)
$g.FillRectangle([System.Drawing.Brushes]::Transparent, 0, 0, 1, 1)

# Bottom metadata strictly inside safe area (above rounded bottom corners)
$fontMeta = New-Object System.Drawing.Font("Segoe UI", 16, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
$brMeta = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 118, 117, 112))
Draw-TrackedCenter $g $Meta $fontMeta $brMeta 1985 2.4
$fontMeta.Dispose()

# Tiny quiet boot label under progress bar
$fontSub = New-Object System.Drawing.Font("Microsoft YaHei UI Light", 18, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
$brSub = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 102, 101, 96))
Draw-TrackedCenter $g "INITIALIZING  ·  SM8150-AC" $fontSub $brSub 1605 3.6
$fontSub.Dispose()

$brInk.Dispose()
$brStone.Dispose()
$brMeta.Dispose()
$brSub.Dispose()
$g.Dispose()

# Save preview PNG
$pngDir = Split-Path -Parent $OutPng
if ($pngDir -and -not (Test-Path $pngDir)) { New-Item -ItemType Directory -Force -Path $pngDir | Out-Null }
$bmp.Save($OutPng, [System.Drawing.Imaging.ImageFormat]::Png)

# Extract exact raw 1080x2232 Format32bppRgb (BGRA) bytes matching Linux simple-framebuffer a8r8g8b8 & gzip -9
$rect = New-Object System.Drawing.Rectangle(0, 0, $W, $H)
$bd = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppRgb)
$rawLen = $bd.Stride * $H
$raw = New-Object byte[] $rawLen
[System.Runtime.InteropServices.Marshal]::Copy($bd.Scan0, $raw, 0, $rawLen)
$bmp.UnlockBits($bd)
$bmp.Dispose()

$gzDir = Split-Path -Parent $OutFbGz
if ($gzDir -and -not (Test-Path $gzDir)) { New-Item -ItemType Directory -Force -Path $gzDir | Out-Null }
$fs = [System.IO.File]::Create($OutFbGz)
$gz = New-Object System.IO.Compression.GZipStream($fs, [System.IO.Compression.CompressionLevel]::Optimal)
$gz.Write($raw, 0, $raw.Length)
$gz.Close()
$fs.Close()

Write-Host ("PNG : {0} ({1:N0} bytes)" -f $OutPng, (Get-Item $OutPng).Length)
Write-Host ("FBGZ: {0} ({1:N0} bytes, raw={2:N0})" -f $OutFbGz, (Get-Item $OutFbGz).Length, $rawLen)
