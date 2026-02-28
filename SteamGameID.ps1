<#
.SYNOPSIS
Get the best matching Steam game ID and name for a given search term.

.DESCRIPTION
Searches Steam using the public storesearch API first. If that fails,
falls back to a local cached app list. Outputs only one result in the format:
    id|name
If no match is found, exits with code 1 and prints an error to stderr.

.PARAMETER GameName
The game name to search for (required).
#>

param(
    [Parameter(Mandatory=$true, Position=0)]
    [string]$GameName
)

Add-Type -AssemblyName System.Web

# ------------------------------------------------------------------------------
# Write messages only to stderr (so stdout remains clean for the result)
# ------------------------------------------------------------------------------
function Write-Stderr {
    param([string]$Message)
    $host.ui.WriteErrorLine($Message)
}

# ------------------------------------------------------------------------------
# Method 1: Use storesearch API
# ------------------------------------------------------------------------------
function Get-BestMatchFromApi {
    param([string]$Term)
    $encoded = [System.Web.HttpUtility]::UrlEncode($Term)
    # Try CN region first, then US as fallback
    $urls = @(
        "https://store.steampowered.com/api/storesearch/?term=$encoded&l=english&cc=CN",
        "https://store.steampowered.com/api/storesearch/?term=$encoded&l=english&cc=US"
    )
    foreach ($url in $urls) {
        try {
            Write-Stderr "Trying API: $url"
            $resp = Invoke-RestMethod -Uri $url -Method Get -UserAgent "PowerShell Script" -ErrorAction Stop
            if ($resp.total -and $resp.total -gt 0) {
                # First, look for an exact match (case-insensitive)
                $exactMatch = $resp.items | Where-Object { $_.name -eq $Term } | Select-Object -First 1
                if ($exactMatch) {
                    Write-Stderr "Found exact match via API: $($exactMatch.name)"
                    return @{ id = $exactMatch.id; name = $exactMatch.name }
                }
                # Otherwise, take the first result (most relevant)
                $first = $resp.items[0]
                Write-Stderr "No exact match, using first API result: $($first.name)"
                return @{ id = $first.id; name = $first.name }
            }
        } catch {
            Write-Stderr "API attempt failed: $($_.Exception.Message)"
        }
    }
    return $null
}

# ------------------------------------------------------------------------------
# Method 2: Download full app list and filter locally (fallback)
# ------------------------------------------------------------------------------
function Get-BestMatchFromLocalList {
    param([string]$Term)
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
            return $null
        }
    }

    # First, try exact match (case-insensitive)
    $exactMatch = $json.applist.apps | Where-Object { $_.name -and $_.name -eq $Term } | Select-Object -First 1
    if ($exactMatch) {
        Write-Stderr "Found exact match in local list: $($exactMatch.name)"
        return @{ id = $exactMatch.appid; name = $exactMatch.name }
    }

    # Fallback to fuzzy match (case-insensitive substring)
    $termLower = $Term.ToLower()
    $fuzzyMatch = $json.applist.apps | Where-Object { $_.name -and $_.name.ToLower().Contains($termLower) } | Select-Object -First 1
    if ($fuzzyMatch) {
        Write-Stderr "No exact match, using fuzzy match: $($fuzzyMatch.name)"
        return @{ id = $fuzzyMatch.appid; name = $fuzzyMatch.name }
    }
    return $null
}

# ------------------------------------------------------------------------------
# Main
# ------------------------------------------------------------------------------
$result = Get-BestMatchFromApi -Term $GameName
if (-not $result) {
    Write-Stderr "Online API returned no results. Trying local app list..."
    $result = Get-BestMatchFromLocalList -Term $GameName
}

if ($result) {
    # Output exactly "id|name"
    Write-Host "$($result.id)|$($result.name)"
    exit 0
} else {
    Write-Stderr "No matching game found for '$GameName'."
    exit 1
}