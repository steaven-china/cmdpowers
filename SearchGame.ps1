<#
.SYNOPSIS
Get one or more matching Steam game IDs and names for a given search term.
If no game name is provided, enters interactive mode with a clean, refreshable UI.

.DESCRIPTION
Searches Steam using the public storesearch API first. If that fails,
falls back to a local cached app list. By default the top five results are
returned (each on its own line as `id|name`); the number of returned matches
can be controlled with -MaxResults. If no match is found, exits with code 1
and prints an error to stderr.

.PARAMETER GameName
Optional game name to search for. If omitted, enters interactive mode.

.PARAMETER MaxResults
Number of matching IDs to return (0 for unlimited). Defaults to 5.
#>

param(
    [Parameter(Position=0)]
    [string]$GameName,

    # how many results to return; 0 means unlimited
    [Parameter(Position=1)]
    [int]$MaxResults = 5
)

Add-Type -AssemblyName System.Web

# ------------------------------------------------------------------------------
# Global flag to suppress stderr output in interactive mode
# ------------------------------------------------------------------------------
$script:InteractiveMode = $false

# ------------------------------------------------------------------------------
# Write messages only to stderr (so stdout remains clean for the result)
# In interactive mode, these messages are suppressed to avoid UI clutter.
# ------------------------------------------------------------------------------
function Write-Stderr {
    param([string]$Message)
    if (-not $script:InteractiveMode) {
        $host.ui.WriteErrorLine($Message)
    }
}

# ------------------------------------------------------------------------------
# Method 1: Use storesearch API - return multiple matches
# ------------------------------------------------------------------------------
function Get-MatchesFromApi {
    param(
        [string]$Term,
        [int]$Max = 5
    )
    $encoded = [System.Web.HttpUtility]::UrlEncode($Term)
    # Try CN region first, then US as fallback
    $urls = @(
        "https://store.steampowered.com/api/storesearch/?term=$encoded&l=english&cc=CN&use_search_spellcheck=1",
        "https://store.steampowered.com/api/storesearch/?term=$encoded&l=english&cc=US&use_search_spellcheck=1"
    )
    foreach ($url in $urls) {
        try {
            Write-Stderr "Trying API: $url"
            $resp = Invoke-RestMethod -Uri $url -Method Get -UserAgent "PowerShell Script" -ErrorAction Stop
            if ($resp.total -and $resp.total -gt 0) {
                $results = @()
                # look for an exact match and put it first
                $exactMatch = $resp.items | Where-Object { $_.name -eq $Term } | Select-Object -First 1
                if ($exactMatch) {
                    Write-Stderr "Found exact match via API: $($exactMatch.name)"
                    $results += @{ id = $exactMatch.id; name = $exactMatch.name }
                }
                foreach ($item in $resp.items) {
                    if ($exactMatch -and $item.id -eq $exactMatch.id) { continue }
                    $results += @{ id = $item.id; name = $item.name }
                    if ($Max -gt 0 -and $results.Count -ge $Max) { break }
                }
                return $results
            }
        } catch {
            Write-Stderr "API attempt failed: $($_.Exception.Message)"
        }
    }
    return @()
}

# ------------------------------------------------------------------------------
# Method 2: Download full app list and filter locally (fallback) - multiple results
# ------------------------------------------------------------------------------
function Get-MatchesFromLocalList {
    param(
        [string]$Term,
        [int]$Max = 5
    )
    $cacheFile = "$env:TEMP\steam_applist.json"
    $cacheMaxAge = (Get-Date).AddDays(-1)  # 1 day cache

    # Download or use cached list
    if (Test-Path $cacheFile) {
        $lastWrite = (Get-Item $cacheFile).LastWriteTime
        if ($lastWrite -gt $cacheMaxAge) {
            Write-Stderr "Using cached app list"
            $json = Get-Content $cacheFile -Raw | ConvertFrom-Json
        } else {
            Write-Stderr "Cache expired, downloading fresh app list..."
            $json = $null
        }
    } else {
        Write-Stderr "No cache found, downloading app list..."
        $json = $null
    }

    if (-not $json) {
        try {
            $url = "https://api.steampowered.com/ISteamApps/GetAppList/v2/"
            Write-Stderr "Downloading from $url ..."
            $resp = Invoke-WebRequest -Uri $url -Method Get -UserAgent "PowerShell Script" -UseBasicParsing
            $json = $resp.Content | ConvertFrom-Json
            # Cache it
            $resp.Content | Out-File -FilePath $cacheFile -Encoding utf8
            Write-Stderr "Download complete, cached."
        } catch {
            Write-Stderr "Failed to download app list: $($_.Exception.Message)"
            return @()
        }
    }

    $results = @()
    # exact match first
    $exactMatch = $json.applist.apps | Where-Object { $_.name -and $_.name -eq $Term } | Select-Object -First 1
    if ($exactMatch) {
        Write-Stderr "Found exact match in local list: $($exactMatch.name)"
        $results += @{ id = $exactMatch.appid; name = $exactMatch.name }
    }

    # fuzzy matches
    $termLower = $Term.ToLower()
    $fuzzyMatches = $json.applist.apps |
        Where-Object { $_.name -and $_.name.ToLower().Contains($termLower) }
    foreach ($app in $fuzzyMatches) {
        if ($exactMatch -and $app.appid -eq $exactMatch.appid) { continue }
        $results += @{ id = $app.appid; name = $app.name }
        if ($Max -gt 0 -and $results.Count -ge $Max) { break }
    }
    return $results
}

# ------------------------------------------------------------------------------
# Main logic: single query or interactive mode
# ------------------------------------------------------------------------------
if ($GameName) {
    # Single query mode (but may return multiple matches)
    $results = Get-MatchesFromApi -Term $GameName -Max $MaxResults
    if (-not $results -or $results.Count -eq 0) {
        Write-Stderr "Online API returned no results. Trying local app list..."
        $results = Get-MatchesFromLocalList -Term $GameName -Max $MaxResults
    }

    if ($results -and $results.Count -gt 0) {
        foreach ($r in $results) {
            Write-Host "$($r.id)|$($r.name)"
        }
        exit 0
    } else {
        Write-Stderr "No matching game found for '$GameName'."
        exit 1
    }
} else {
    # Interactive mode with clean, refreshable UI
    $script:InteractiveMode = $true
    Clear-Host

    # track how many result lines were printed last time so we can clear them
    $script:LastResultCount = 0

    while ($true) {
        # Move to line 0 for prompt
        [Console]::SetCursorPosition(0, 0)
        # Clear the line
        Write-Host (" " * [Console]::WindowWidth) -NoNewline
        [Console]::SetCursorPosition(0, 0)
        Write-Host "Enter game name (empty or 'exit' to quit): " -NoNewline

        $inputName = [Console]::ReadLine()
        if ([string]::IsNullOrWhiteSpace($inputName) -or $inputName -eq "exit") {
            break
        }

        # Perform search
        $results = Get-MatchesFromApi -Term $inputName -Max $MaxResults
        if (-not $results -or $results.Count -eq 0) {
            $results = Get-MatchesFromLocalList -Term $inputName -Max $MaxResults
        }

        # clear previous result lines
        for ($line = 1; $line -le $script:LastResultCount; $line++) {
            [Console]::SetCursorPosition(0, $line)
            Write-Host (" " * [Console]::WindowWidth) -NoNewline
        }

        if ($results -and $results.Count -gt 0) {
            $script:LastResultCount = $results.Count
            for ($i = 0; $i -lt $results.Count; $i++) {
                [Console]::SetCursorPosition(0, 1 + $i)
                Write-Host "$($results[$i].id)|$($results[$i].name)"
            }
        } else {
            $script:LastResultCount = 1
            [Console]::SetCursorPosition(0, 1)
            Write-Host "No matching game found for '$inputName'."
        }
    }
    Clear-Host
    exit 0
}
