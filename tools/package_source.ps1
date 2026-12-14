param([string]$OutputFile = 'Quiz-Management-System-delivery.zip')

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root = (Resolve-Path (Split-Path -Parent $PSScriptRoot)).Path
if (-not [System.IO.Path]::IsPathRooted($OutputFile)) { $OutputFile = Join-Path $root $OutputFile }
$destination = [System.IO.Path]::GetFullPath($OutputFile)
if (Test-Path -LiteralPath $destination) { throw "The archive already exists at $destination. Choose a new output file." }
$include = @('lib', 'android', 'web', 'supabase', 'test', 'docs', 'tools', 'README.md', 'pubspec.yaml', 'pubspec.lock', 'analysis_options.yaml', 'config.example.json', 'web_dev_config.yaml', '.gitignore', '.metadata')
$configEntry = 'lib/core/config/supabase_config.dart'
$localSettings = [regex]'(?m)^[ \t]*(static const _saved(?:Url|PublishableKey))\s*=\s*''[^''\r\n]*'';'
$config = Get-Content -Raw -LiteralPath (Join-Path $root $configEntry)
if ($localSettings.Matches($config).Count -ne 2) { throw 'Could not identify both saved Supabase settings in the configuration file.' }
$config = $localSettings.Replace($config, '  $1 = '''';')

$archive = [System.IO.Compression.ZipFile]::Open($destination, [System.IO.Compression.ZipArchiveMode]::Create)
try {
  foreach ($entry in $include) {
    $path = Join-Path $root $entry
    if (-not (Test-Path -LiteralPath $path)) { continue }
    $item = Get-Item -LiteralPath $path -Force
    $files = if ($item.PSIsContainer) { Get-ChildItem -LiteralPath $path -File -Recurse -Force } else { @($item) }
    foreach ($file in $files) {
      $relative = $file.FullName.Substring($root.Length + 1).Replace('\','/')
      if ($relative -match '(^|/)(\.git|\.gradle|\.dart_tool|\.cxx|\.kotlin|build|\.idea|\.pub-cache)(/|$)' -or
          $relative -match '(^|/)(local\.properties|key\.properties|\.env(?:\.[^/]+)?|[^/]+\.keystore|[^/]+\.jks|[^/]+\.iml|GeneratedPluginRegistrant\.java)$') { continue }
      if ($relative -eq $configEntry) {
        $configZipEntry = $archive.CreateEntry($relative, [System.IO.Compression.CompressionLevel]::Optimal)
        $writer = [System.IO.StreamWriter]::new($configZipEntry.Open())
        try { $writer.Write($config) } finally { $writer.Dispose() }
        continue
      }
      [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $file.FullName, $relative, [System.IO.Compression.CompressionLevel]::Optimal) | Out-Null
    }
  }
} finally { $archive.Dispose() }
Write-Output $destination
