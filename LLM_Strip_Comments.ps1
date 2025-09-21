# StripJava.ps1
# Double-click to run: processes all .java files recursively under this folder
# and writes a single CombinedJavaCode.txt in the same folder

# Ensure script runs from its own folder
Set-Location -Path (Split-Path -Parent $MyInvocation.MyCommand.Path)

$ScriptPath = Get-Location
$OutputFile = Join-Path $ScriptPath "CombinedJavaCode.txt"

# Clear output file
"" | Out-File -FilePath $OutputFile -Encoding utf8

# Get all Java files recursively
$javaFiles = Get-ChildItem -Path $ScriptPath -Recurse -Filter *.java

foreach ($file in $javaFiles) {
    $content = Get-Content $file.FullName -Raw

    # Remove block comments (/* ... */ and /** ... */)
    $content = [regex]::Replace($content, "/\*.*?\*/", "", "Singleline, Multiline")

    # Remove line comments (//...)
    $content = [regex]::Replace($content, "//.*", "")

    # Split into lines
    $lines = $content -split "`r?`n"

    # Filter out imports, package statements, and empty/whitespace-only lines
    $filtered = $lines | Where-Object {
        ($_ -notmatch "^\s*import\s+") -and
        ($_ -notmatch "^\s*package\s+") -and
        ($_ -match "\S")
    }

    # Write filename header
    Add-Content -Path $OutputFile -Value ("FILE: " + $file.Name)

    # Write filtered code
    $filtered | ForEach-Object { Add-Content -Path $OutputFile -Value $_ }

    # Add a blank line for separation
    Add-Content -Path $OutputFile -Value ""
}

Write-Output "Done. Results saved to $OutputFile"
