param (
    [Parameter(Mandatory=$true, Position=0)]
    [string]$InputFile,

    [Parameter(Mandatory=$false, Position=1)]
    [string]$OutputFile,

    [Parameter(Mandatory=$false)]
    [string]$ArrayName
)

# Prüfen, ob Eingabedatei existiert
if (-not (Test-Path $InputFile)) {
    Write-Error "Datei nicht gefunden: $InputFile"
    exit 1
}

$item = Get-Item $InputFile

# Standard-Ausgabedatei festlegen, falls nicht angegeben (z.B. datei.bin -> datei.c)
if ([string]::IsNullOrWhiteSpace($OutputFile)) {
    $OutputFile = [System.IO.Path]::ChangeExtension($item.FullName, ".c")
}

# Gültigen C-Variablennamen aus Dateinamen generieren, falls nicht angegeben
if ([string]::IsNullOrWhiteSpace($ArrayName)) {
    $ArrayName = $item.BaseName -replace '[^a-zA-Z0-9_]', '_'
    if ($ArrayName -match '^[0-9]') { $ArrayName = "_" + $ArrayName }
}

Write-Host "Konvertiere '$($item.Name)' -> '$OutputFile'..." -ForegroundColor Cyan

# Bytes einlesen
$bytes = [System.IO.File]::ReadAllBytes($item.FullName)
$len = $bytes.Length

# StringBuilder für hohe Performance auch bei größeren Dateien
$sb = [System.Text.StringBuilder]::new($len * 6 + 256)

[void]$sb.AppendLine("// Automatisch generiert aus: $($item.Name)")
[void]$sb.AppendLine("#include <stddef.h>")
[void]$sb.AppendLine("")
[void]$sb.AppendLine("const unsigned char ${ArrayName}[] = {")

# Bytes in 16er-Blöcken formatieren
for ($i = 0; $i -lt $len; $i += 16) {
    $end = [Math]::Min($i + 15, $len - 1)
    $hexLine = for ($j = $i; $j -le $end; $j++) {
        "0x{0:X2}" -f $bytes[$j]
    }
    
    $lineStr = "    " + ($hexLine -join ", ")
    if ($end -lt ($len - 1)) {
        $lineStr += ","
    }
    [void]$sb.AppendLine($lineStr)
}

[void]$sb.AppendLine("};")
[void]$sb.AppendLine("")
[void]$sb.AppendLine("const size_t ${ArrayName}_len = $len;")

# Datei als ASCII/UTF8 ohne BOM speichern
[System.IO.File]::WriteAllText($OutputFile, $sb.ToString(), [System.Text.Encoding]::ASCII)

Write-Host "Fertig! ($len Bytes geschrieben)" -ForegroundColor Green
