Add-Type -AssemblyName System.Drawing
function New-QuizIcon([string]$Path, [int]$Size) {
  $bitmap = [System.Drawing.Bitmap]::new($Size, $Size)
  $g = [System.Drawing.Graphics]::FromImage($bitmap)
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $g.Clear([System.Drawing.ColorTranslator]::FromHtml('#4F46E5'))
  $white = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::White)
  $accent = [System.Drawing.Pen]::new([System.Drawing.ColorTranslator]::FromHtml('#06B6D4'), $Size * 0.045)
  $accent.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
  $accent.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
  $points = [System.Drawing.PointF[]]@(
    [System.Drawing.PointF]::new($Size*.18,$Size*.34), [System.Drawing.PointF]::new($Size*.43,$Size*.22),
    [System.Drawing.PointF]::new($Size*.69,$Size*.34), [System.Drawing.PointF]::new($Size*.43,$Size*.46))
  $g.FillPolygon($white, $points)
  $pen = [System.Drawing.Pen]::new([System.Drawing.Color]::White, $Size*.045)
  $g.DrawLine($pen, [single]($Size*.26), [single]($Size*.42), [single]($Size*.26), [single]($Size*.59))
  $g.DrawLine($pen, [single]($Size*.26), [single]($Size*.59), [single]($Size*.43), [single]($Size*.67))
  $g.DrawLine($pen, [single]($Size*.43), [single]($Size*.67), [single]($Size*.6), [single]($Size*.59))
  $g.DrawLine($pen, [single]($Size*.6), [single]($Size*.59), [single]($Size*.6), [single]($Size*.42))
  $g.DrawLine($accent, [single]($Size*.61), [single]($Size*.73), [single]($Size*.69), [single]($Size*.81))
  $g.DrawLine($accent, [single]($Size*.69), [single]($Size*.81), [single]($Size*.86), [single]($Size*.62))
  $bitmap.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $white.Dispose(); $accent.Dispose(); $pen.Dispose(); $bitmap.Dispose()
}
$root = Split-Path -Parent $PSScriptRoot
@{ 'mipmap-mdpi'=48; 'mipmap-hdpi'=72; 'mipmap-xhdpi'=96; 'mipmap-xxhdpi'=144; 'mipmap-xxxhdpi'=192 }.GetEnumerator() | ForEach-Object {
  New-QuizIcon (Join-Path $root "android/app/src/main/res/$($_.Key)/ic_launcher.png") $_.Value
}
New-QuizIcon (Join-Path $root 'web/favicon.png') 32
foreach ($size in @(192,512)) {
  New-QuizIcon (Join-Path $root "web/icons/Icon-$size.png") $size
  New-QuizIcon (Join-Path $root "web/icons/Icon-maskable-$size.png") $size
}
