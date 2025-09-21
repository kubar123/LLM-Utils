# Save as GenerateCodeSummary.ps1

# Instruction header for LLM
$instructionHeader = @"
# Instructions for LLM:
# - Use the following summary to answer questions about the code structure.
# - Trivial getters/setters are grouped per class.
# - Methods include visibility (if language supports it), static/instance, non-void return type, and annotations/decorators.
# - Only consider classes, methods, and relationships; ignore method bodies unless trivial.
# - Relationships include instance variables or fields that are other classes in this codebase.
# - Normalization rules:
#   - If visibility is missing (e.g. JavaScript), assume public.
#   - If return types are missing, leave blank.
#   - If implements/interfaces not present, ignore.
"@

# --------- FUNCTIONS ----------

function Get-LanguageType {
    param([string]$filePath)

    switch -Regex ($filePath) {
        '\.java$'      { return "Java" }
        '\.ts$'        { return "TypeScript" }
        '\.js$'        { return "JavaScript" }
        default        { return "Unknown" }
    }
}

function Get-CodeInfo {
    param (
        [string]$filePath,
        [string[]]$allClassNames
    )

    $lang = Get-LanguageType $filePath
    $lines = Get-Content $filePath

    $classes = @()
    $currentClass = $null
    $methodBuffer = @()
    $inMethod = $false
    $braceCount = 0
    $methodSignature = ""
    $methodAnnotations = @()

    foreach ($line in $lines) {
        $trim = $line.Trim()
        if ($trim -match '^\s*(//|/\*|\*).*') { continue }

        # --- Annotations/Decorators ---
        if ($trim -match '^@\w+') {
            $methodAnnotations += $trim
            continue
        }

        # --- Class Declaration ---
        switch ($lang) {
            "Java" {
                if ($trim -match 'class\s+(\w+)(?:\s+extends\s+(\w+))?(?:\s+implements\s+([\w, ]+))?') {
                    $currentClass = @{
                        Name = $matches[1]
                        Extends = $matches[2]
                        Implements = $matches[3]
                        Methods = @()
                        GettersSetters = @()
                        Uses = @()
                    }
                    $classes += $currentClass
                    continue
                }
            }
            "TypeScript" {
                if ($trim -match 'class\s+(\w+)(?:\s+extends\s+(\w+))?(?:\s+implements\s+([\w, ]+))?') {
                    $currentClass = @{
                        Name = $matches[1]
                        Extends = $matches[2]
                        Implements = $matches[3]
                        Methods = @()
                        GettersSetters = @()
                        Uses = @()
                    }
                    $classes += $currentClass
                    continue
                }
            }
            "JavaScript" {
                if ($trim -match 'class\s+(\w+)(?:\s+extends\s+(\w+))?') {
                    $currentClass = @{
                        Name = $matches[1]
                        Extends = $matches[2]
                        Implements = $null
                        Methods = @()
                        GettersSetters = @()
                        Uses = @()
                    }
                    $classes += $currentClass
                    continue
                }
            }
        }

        if (-not $currentClass) { continue }

        # --- Relationships (fields that use other classes) ---
        if ($trim -match '^(public|private|protected)?\s*(static)?\s*(final)?\s*([\w<>]+)\s+(\w+)\s*(=.+)?;') {
            $varType = $matches[4]
            if ($allClassNames -contains $varType) {
                $currentClass.Uses += $varType
            }
        }
        elseif ($lang -in @("TypeScript","JavaScript") -and $trim -match '(\w+)\s*:\s*([\w<>]+)') {
            $varType = $matches[2]
            if ($allClassNames -contains $varType) {
                $currentClass.Uses += $varType
            }
        }

        # --- Method Signatures ---
        if (-not $inMethod -and $trim -match '\(.*\).*{') {
            $inMethod = $true
            $methodSignature = $trim
            $methodBuffer = @($trim)
            $braceCount = ($trim.ToCharArray() | Where-Object {$_ -eq '{'}).Count - ($trim.ToCharArray() | Where-Object {$_ -eq '}'}).Count
            continue
        }

        if ($inMethod) {
            $methodBuffer += $trim
            $braceCount += ($trim.ToCharArray() | Where-Object {$_ -eq '{'}).Count
            $braceCount -= ($trim.ToCharArray() | Where-Object {$_ -eq '}'}).Count

            if ($braceCount -eq 0) {
                $body = ($methodBuffer -join " ")

                switch ($lang) {
                    "Java" {
                        if ($methodSignature -match '(public|private|protected)?\s*(static)?\s*([\w<>[\]]+)\s+(\w+)\s*\(([^)]*)\)') {
                            $visibility = if ($matches[1]) { $matches[1] } else { "public" }
                            $static = $matches[2]
                            $returnType = $matches[3]
                            $methodName = $matches[4]
                            $parameters = $matches[5]

                            $typeInfo = if ($static) { 'static' } else { 'instance' }

                            $isTrivial = (($body -match 'return\s+\w+;' -or $body -match '\w+\s*=\s*.+;') -and $methodName -match '^(get|set).+')

                            if ($isTrivial) {
                                $paramStr = if ($parameters) { $parameters } else { "" }
                                $currentClass.GettersSetters += "$methodName($paramStr)"
                            } else {
                                $returnStr = if ($returnType -ne 'void') { ": $returnType" } else { "" }
                                $annotationStr = if ($methodAnnotations.Count -gt 0) { ($methodAnnotations -join " ") + " " } else { "" }
                                $currentClass.Methods += "$annotationStr$methodName($parameters)$returnStr [$visibility, $typeInfo]"
                            }
                        }
                    }
                    "TypeScript" {
                        if ($methodSignature -match '(public|private|protected)?\s*(static)?\s*(async)?\s*(\w+)\s*\(([^)]*)\)(:\s*([\w<>\[\]]+))?') {
                            $visibility = if ($matches[1]) { $matches[1] } else { "public" }
                            $static = $matches[2]
                            $async = $matches[3]
                            $methodName = $matches[4]
                            $parameters = $matches[5]
                            $returnType = $matches[7]

                            $typeInfo = @()
                            if ($static) { $typeInfo += 'static' } else { $typeInfo += 'instance' }
                            if ($async) { $typeInfo += 'async' }

                            if ([string]::IsNullOrEmpty($returnType)) {
                                $returnStr = ""
                            } else {
                                $returnStr = ": $returnType"
                            }

                            $currentClass.Methods += "$methodName($parameters)$returnStr [$visibility, $($typeInfo -join ', ')]"
                        }
                    }
                    "JavaScript" {
                        if ($methodSignature -match '(static)?\s*(async)?\s*(\w+)\s*\(([^)]*)\)') {
                            $static = $matches[1]
                            $async = $matches[2]
                            $methodName = $matches[3]
                            $parameters = $matches[4]

                            $typeInfo = @()
                            if ($static) { $typeInfo += 'static' } else { $typeInfo += 'instance' }
                            if ($async) { $typeInfo += 'async' }

                            $currentClass.Methods += "$methodName($parameters) [public, $($typeInfo -join ', ')]"
                        }
                    }
                }

                # Reset method parse
                $inMethod = $false
                $methodBuffer = @()
                $methodSignature = ""
                $methodAnnotations = @()
            }
        }
    }

    return $classes
}

# --------- MAIN ----------

$startDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$output = "info.md"

# Get all class names first
$allClassNames = Get-ChildItem -Path $startDir -Recurse -Include *.java, *.ts, *.js | ForEach-Object {
    $content = Get-Content $_.FullName
    foreach ($line in $content) {
        if ($line -match 'class\s+(\w+)') { $matches[1] }
    }
} | Sort-Object -Unique

# Write instruction header
$instructionHeader | Out-File $output -Encoding UTF8

# Process all files
Get-ChildItem -Path $startDir -Recurse -Include *.java, *.ts, *.js | ForEach-Object {
    $codeFile = $_.FullName
    $classes = Get-CodeInfo -filePath $codeFile -allClassNames $allClassNames

    foreach ($cls in $classes) {
        $header = "ClassName: $($cls.Name)"
        if ($cls.Extends) { $header += " extends $($cls.Extends)" }
        if ($cls.Implements) { $header += " implements $($cls.Implements)" }
        $header | Out-File $output -Append -Encoding UTF8

        if ($cls.Uses.Count -gt 0) {
            "Uses: $($cls.Uses -join ', ')" | Out-File $output -Append -Encoding UTF8
        }

        if ($cls.GettersSetters.Count -gt 0) {
            "Getters and Setters: $($cls.GettersSetters -join ', ')" | Out-File $output -Append -Encoding UTF8
        }

        if ($cls.Methods.Count -gt 0) {
            "Methods:" | Out-File $output -Append -Encoding UTF8
            foreach ($m in $cls.Methods) {
                "  $m" | Out-File $output -Append -Encoding UTF8
            }
        }

        "" | Out-File $output -Append -Encoding UTF8
    }
}

Write-Host ("Code summary saved to {0}" -f $output)
