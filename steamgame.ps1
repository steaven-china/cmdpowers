<#
.SYNOPSIS
Launch a Steam game by ID or search term.

.DESCRIPTION
By default the script expects input in the form of "id|name" on the
last line, which is typically produced by an external helper such as
`SteamGameID.ps1` or `SearchGame.ps1`.  You may also supply that output
via `-Command` (executed in a subprocess) or `-InputFile`.

To remove the dependency on an external search helper, the script now
includes the search logic directly.  Use `-GameName` (optionally with
`-MaxResults`) to query Steam and automatically open the resulting game
IDs.  When multiple results are returned all matching URIs are launched.

.PARAMETER Command
Command to execute (e.g., ".\SteamGameID.ps1" or "& '.\script.ps1' -Param value").

.PARAMETER InputFile
Optional: read output from a file instead of executing a command.

.PARAMETER Store
Use `-Store` to open the store page; otherwise the game will be run by
using the `steam://run/` scheme.

.PARAMETER Run
Explicitly specify run mode (default).

.PARAMETER GameName
Game name to search for directly.  When provided the script ignores
`-Command`/`-InputFile` and performs an online/local lookup itself.

.PARAMETER MaxResults
Number of search results to retrieve when using `-GameName`.  Defaults to
1; set higher to open multiple matching IDs.
#>

param(
    [Parameter(Position=0)]
    [string]$GameName,       # Game name to search for directly (positional)

    [Parameter(Position=1)]
    [string]$Command,        # Command to execute (e.g., ".\SteamGameID.ps1" or "& '.\script.ps1' -Param value")

    [Parameter(Position=2)]
    [string]$InputFile,      # Optional: read output from a file instead of executing a command

    [switch]$Store,          # Use -Store to open the store page; otherwise run the game
    [switch]$Run,            # Explicitly specify run mode (default)

    [switch]$Help,          # Show help/usage
    [int]$MaxResults = 1     # Number of matches to retrieve when using -GameName
)

# Determine mode: store or run
$mode = if ($Store) { "store" } else { "run" }

# NOTE: positional GameName is now first parameter, so invoking `steamgame Foo` works
# exactly like `steamgame -GameName Foo` and bypasses the older -Command/-InputFile logic.

# If user asked for help, print usage and exit
if ($Help) {
        $usage = @'
Usage: steamgame.ps1 [GameName] [-MaxResults N] [-Store] [-Command "<cmd>"] [-InputFile <file>] [--help]

Options:
    GameName         Positional: game name to search and open.
    -MaxResults N    Number of matches to open (default 1).
    -Store           Open the store page instead of running the game.
    -Command         Run external command that outputs id|name lines.
    -InputFile       Read id|name lines from a file.
    -Help            Show this help text.

Examples:
    steamgame.ps1 "Portal"
    steamgame.ps1 "Portal" -MaxResults 2 -Store
    "400|Portal" | .\steamgame.ps1
'@
        Write-Host $usage
        exit 0
}

# ------------------------------------------------------------------------------
# Embedded search logic from SearchGame.ps1 (so no external dependency required)
# ------------------------------------------------------------------------------
Add-Type -AssemblyName System.Web

function Write-Stderr {
    param([string]$Message)
    $host.ui.WriteErrorLine($Message)
}

function Get-MatchesFromApi {
    param([string]$Term, [int]$MaxResults = 1)
    $encoded = [System.Web.HttpUtility]::UrlEncode($Term)
    $urls = @(
        "https://store.steampowered.com/api/storesearch/?term=$encoded&l=english&cc=CN",
        "https://store.steampowered.com/api/storesearch/?term=$encoded&l=english&cc=US"
    )
    foreach ($url in $urls) {
        try {
            Write-Stderr "Trying API: $url"
            $resp = Invoke-RestMethod -Uri $url -Method Get -UserAgent "PowerShell Script" -ErrorAction Stop -TimeoutSec 15
            if ($resp.total -and $resp.total -gt 0) {
                $validItems = $resp.items | Where-Object { $_ -ne $null }
                $items = $validItems | Select-Object -First $MaxResults
                return $items | ForEach-Object { @{ id = $_.id; name = $_.name } }
            }
        } catch {
            Write-Stderr "API attempt failed: $($_.Exception.Message)"
        }
    }
    return @()
}

function Get-MatchesFromLocalList {
    param([string]$Term, [int]$MaxResults = 1)
    $cacheFile = "$env:TEMP\steam_applist.json"
    $cacheMaxAge = (Get-Date).AddDays(-1)
    $json = $null
    if (Test-Path $cacheFile) {
        $lastWrite = (Get-Item $cacheFile).LastWriteTime
        if ($lastWrite -gt $cacheMaxAge) {
            Write-Stderr "Using cached app list"
            try {
                $json = Get-Content $cacheFile -Raw -Encoding utf8 | ConvertFrom-Json -ErrorAction Stop
            } catch {
                Write-Stderr "Cached file corrupted, re-downloading..."
                Remove-Item $cacheFile -Force -ErrorAction SilentlyContinue
                $json = $null
            }
        } else {
            Write-Stderr "Cache expired, downloading fresh app list..."
        }
    } else {
        Write-Stderr "No cache found, downloading app list..."
    }
    if (-not $json) {
        try {
            $url = "https://api.steampowered.com/ISteamApps/GetAppList/v2/"
            Write-Stderr "Downloading from $url ..."
            $resp = Invoke-WebRequest -Uri $url -Method Get -UserAgent "PowerShell Script" -UseBasicParsing -TimeoutSec 30
            $json = $resp.Content | ConvertFrom-Json
            try {
                $resp.Content | Out-File -FilePath $cacheFile -Encoding utf8 -ErrorAction Stop
                Write-Stderr "Download complete, cached."
            } catch {
                Write-Stderr "Warning: Failed to write cache file: $($_.Exception.Message)"
            }
        } catch {
            Write-Stderr "Failed to download app list: $($_.Exception.Message)"
            return @()
        }
    }
    $apps = $json.applist.apps | Where-Object { $_ -ne $null }
    $exactMatches = $apps | Where-Object { $_.name -and $_.name -eq $Term } | Select-Object -First $MaxResults
    if ($exactMatches.Count -lt $MaxResults) {
        $need = $MaxResults - $exactMatches.Count
        $exactIds = $exactMatches | ForEach-Object { $_.appid }
        $termLower = $Term.ToLower()
        $fuzzyMatches = $apps | Where-Object {
            $_.name -and
            $_.name.ToLower().Contains($termLower) -and
            $exactIds -notcontains $_.appid
        } | Select-Object -First $need
        $allMatches = $exactMatches + $fuzzyMatches
    } else {
        $allMatches = $exactMatches
    }
    return $allMatches | ForEach-Object { @{ id = $_.appid; name = $_.name } }
}

$outputLines = @()

if ($GameName) {
    # integrated lookup replaces external helper
    $results = @()
    $apiResults = Get-MatchesFromApi -Term $GameName -MaxResults $MaxResults
    $results += $apiResults
    if ($results.Count -lt $MaxResults) {
        $need = $MaxResults - $results.Count
        $localResults = Get-MatchesFromLocalList -Term $GameName -MaxResults $need
        $existing = $results | ForEach-Object { $_.id }
        $results += ($localResults | Where-Object { $existing -notcontains $_.id })
    }
    if ($results.Count -eq 0) {
        Write-Error "No matching game found for '$GameName'."
        exit 1
    }
    $outputLines = $results | ForEach-Object { "$($_.id)|$($_.name)" }
}
elseif ($Command) {
    Write-Host "Executing command: $Command"
    # Execute the command in a new PowerShell process, merging all output streams
    $output = powershell -Command $Command *>&1
    $outputLines = @($output)
    if ($outputLines.Count -eq 0) {
        Write-Error "Error: Command produced no output."
        exit 1
    }
}
elseif ($InputFile) {
    if (-not (Test-Path $InputFile)) {
        Write-Error "Error: Input file '$InputFile' not found."
        exit 1
    }
    $outputLines = Get-Content $InputFile
    if ($outputLines.Count -eq 0) {
        Write-Error "Error: Input file is empty."
        exit 1
    }
}
else {
    # Traditional pipeline input
    $outputLines = @($input)
    if ($outputLines.Count -eq 0) {
        Write-Error "Error: No input received. Please pipe data, specify -Command, or -InputFile."
        exit 1
    }
}

# Iterate through each result line and launch the URI
foreach ($line in $outputLines) {
    $trimmed = $line.Trim()
    if ($trimmed -match '^(\d+)\|(.+)$') {
        $id   = $matches[1]
        $name = $matches[2]

        $uri = "steam://$mode/$id"
        Write-Host "Launching: $uri ($name)"
        Start-Process $uri
    } else {
        Write-Error "Error: Line format is incorrect. Expected 'number|game name'. Actual: $trimmed"
        exit 1
    }
}