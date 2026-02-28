# Set console encoding to UTF-8 to avoid Chinese character garbling
# [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new()
# $OutputEncoding = [System.Text.UTF8Encoding]::new()

# Define the fonts folder path
$fontsPath = "C:\WINDOWS\Fonts"

# Check if the folder exists
if (-not (Test-Path $fontsPath)) {
    Write-Host "Error: Fonts folder does not exist!" -ForegroundColor Red
    exit 1
}

# Get all font files (exclude directories, only get files)
$fontFiles = Get-ChildItem -Path $fontsPath -File | Sort-Object Name

# If no font files are found
if ($fontFiles.Count -eq 0) {
    Write-Host "No font files found." -ForegroundColor Yellow
    exit 0
}

# Global variables
$global:allDisplayItems = $null  # All display items
$global:filteredItems = $null    # Filtered display items
$global:currentItems = $null     # Currently displayed items (may be filtered)
$global:currentFilter = ""       # Current filter condition

# Initialize data
function Initialize-Data {
    # Group by file extension
    $groupedFonts = $fontFiles | Group-Object -Property { $_.Extension.ToLower() }
    
    # Prepare display data
    $displayItems = @()
    
    # Iterate through each group, add group identifier and extension info for each file
    foreach ($group in $groupedFonts) {
        $extension = $group.Name
        if ([string]::IsNullOrEmpty($extension)) {
            $extension = "(No Extension)"
        }
        
        # Create display item for each file in the group
        foreach ($file in $group.Group) {
            $displayItems += [PSCustomObject]@{
                FileName = $file.Name
                Extension = $extension
                GroupHeader = $extension  # Used for group display
                FullPath = $file.FullName
                LastWriteTime = $file.LastWriteTime
                Size = $file.Length
            }
        }
    }
    
    # Sort by extension and file name to ensure groups are contiguous
    $global:allDisplayItems = $displayItems | Sort-Object Extension, FileName
    $global:filteredItems = $global:allDisplayItems
    $global:currentItems = $global:filteredItems
}

# Apply filter conditions
function Apply-Filter {
    param([string]$filterText)
    
    $global:currentFilter = $filterText
    
    if ([string]::IsNullOrWhiteSpace($filterText)) {
        $global:filteredItems = $global:allDisplayItems
    } else {
        # Case-insensitive file name search
        $global:filteredItems = $global:allDisplayItems | Where-Object { 
            $_.FileName -like "*$filterText*" -or 
            $_.FileName.ToLower().Contains($filterText.ToLower())
        }
    }
    
    $global:currentItems = $global:filteredItems
    Write-Host "Found $($global:filteredItems.Count) matching files" -ForegroundColor Green
    Start-Sleep -Seconds 1
}

# Clear screen function
function Clear-Console {
    Clear-Host
}

# Display header
function Show-Header {
    param([int]$page, [int]$totalPages)
    
    Write-Host "=" * $consoleWidth -ForegroundColor Cyan
    Write-Host " Font File List (Grouped by Extension) " -ForegroundColor Yellow -NoNewline
    Write-Host " - Page $page / $totalPages" -ForegroundColor Green
    
    # Display current filter condition
    if (![string]::IsNullOrWhiteSpace($global:currentFilter)) {
        Write-Host " Filter: " -ForegroundColor Magenta -NoNewline
        Write-Host "'$global:currentFilter'" -ForegroundColor Red
    } else {
        Write-Host ""
    }
    
    Write-Host " Path: C:\WINDOWS\Fonts" -ForegroundColor Gray
    Write-Host "=" * $consoleWidth -ForegroundColor Cyan
    Write-Host ""
}

# Display statistics
function Show-Statistics {
    Write-Host " Statistics:" -ForegroundColor Magenta
    
    # If filtering, show filtered statistics
    if (![string]::IsNullOrWhiteSpace($global:currentFilter)) {
        Write-Host "   - Matching files: $($global:filteredItems.Count)" -ForegroundColor White
        Write-Host "   - Total files: $($global:allDisplayItems.Count)" -ForegroundColor White
        
        # Statistics by extension (after filtering)
        $filteredGroups = $global:filteredItems | Group-Object -Property Extension
        foreach ($group in $filteredGroups) {
            $ext = $group.Name
            $count = $group.Count
            Write-Host "   - $ext : $count files" -ForegroundColor White
        }
    } else {
        Write-Host "   - Total files: $($global:allDisplayItems.Count)" -ForegroundColor White
        
        # Statistics by extension
        $allGroups = $global:allDisplayItems | Group-Object -Property Extension
        foreach ($group in $allGroups) {
            $ext = $group.Name
            $count = $group.Count
            Write-Host "   - $ext : $count files" -ForegroundColor White
        }
    }
    Write-Host ""
}

# Display paginated content
function Show-Page {
    param(
        [int]$page,
        [array]$items,
        [int]$pageSize
    )
    
    $startIndex = ($page - 1) * $pageSize
    $endIndex = [math]::Min($startIndex + $pageSize - 1, $items.Count - 1)
    
    if ($items.Count -eq 0) {
        Write-Host " No matching font files." -ForegroundColor Yellow
        return
    }
    
    $currentGroup = ""
    
    # Create arrays for two-column content
    $leftColumn = @()
    $rightColumn = @()
    
    for ($i = $startIndex; $i -le $endIndex; $i++) {
        $item = $items[$i]
        $rowNumber = $i - $startIndex + 1
        
        # Check if odd row (left column) or even row (right column)
        if ($rowNumber % 2 -eq 1) {
            # Left column
            $leftColumn += $item
        } else {
            # Right column
            $rightColumn += $item
        }
    }
    
    # Ensure both columns have equal rows (fill with null objects)
    $maxRows = [math]::Max($leftColumn.Count, $rightColumn.Count)
    while ($leftColumn.Count -lt $maxRows) {
        $leftColumn += $null
    }
    while ($rightColumn.Count -lt $maxRows) {
        $rightColumn += $null
    }
    
    # Display two-column content
    for ($r = 0; $r -lt $maxRows; $r++) {
        $leftItem = $leftColumn[$r]
        $rightItem = $rightColumn[$r]
        
        # Build left column display text
        if ($leftItem -ne $null) {
            # Check for group change (only when group header needs to be displayed)
            if ($leftItem.GroupHeader -ne $currentGroup) {
                $currentGroup = $leftItem.GroupHeader
                $groupDisplay = "[$currentGroup]".PadRight($colWidth - 2)
                Write-Host (" " * $col1Start) -NoNewline
                Write-Host $groupDisplay -ForegroundColor Yellow -NoNewline
            } else {
                $displayName = $leftItem.FileName
                if ($displayName.Length -gt $colWidth - 2) {
                    $displayName = $displayName.Substring(0, $colWidth - 5) + "..."
                }
                Write-Host (" " * $col1Start) -NoNewline
                
                # If filtering, highlight matching parts
                if (![string]::IsNullOrWhiteSpace($global:currentFilter)) {
                    Highlight-Match -text $displayName -pattern $global:currentFilter -NoNewline
                } else {
                    Write-Host $displayName.PadRight($colWidth - 2) -ForegroundColor White -NoNewline
                }
            }
        } else {
            Write-Host (" " * $col1Start) -NoNewline
            Write-Host (" " * ($colWidth - 2)) -NoNewline
        }
        
        # Build right column display text
        if ($rightItem -ne $null) {
            $displayName = $rightItem.FileName
            if ($displayName.Length -gt $colWidth - 2) {
                $displayName = $displayName.Substring(0, $colWidth - 5) + "..."
            }
            Write-Host (" " * ($col2Start - $col1Start - $colWidth)) -NoNewline
            
            # If filtering, highlight matching parts
            if (![string]::IsNullOrWhiteSpace($global:currentFilter)) {
                Highlight-Match -text $displayName -pattern $global:currentFilter
            } else {
                Write-Host $displayName.PadRight($colWidth - 2) -ForegroundColor White
            }
        } else {
            Write-Host ""
        }
    }
}

# Highlight matching text
function Highlight-Match {
    param(
        [string]$text,
        [string]$pattern,
        [switch]$NoNewline
    )
    
    if ([string]::IsNullOrWhiteSpace($pattern) -or $text.Length -eq 0) {
        if ($NoNewline) {
            Write-Host $text.PadRight($colWidth - 2) -ForegroundColor White -NoNewline
        } else {
            Write-Host $text.PadRight($colWidth - 2) -ForegroundColor White
        }
        return
    }
    
    $index = $text.ToLower().IndexOf($pattern.ToLower())
    if ($index -ge 0) {
        # Match found, split into three parts: prefix, match, suffix
        $prefix = $text.Substring(0, $index)
        $match = $text.Substring($index, $pattern.Length)
        $suffix = $text.Substring($index + $pattern.Length)
        
        # Ensure total length doesn't exceed column width
        $totalLength = $prefix.Length + $match.Length + $suffix.Length
        $availableWidth = $colWidth - 2
        
        if ($totalLength -gt $availableWidth) {
            # Needs truncation
            if ($prefix.Length -gt $availableWidth / 3) {
                $prefix = "..." + $prefix.Substring($prefix.Length - 10)
            }
            if ($suffix.Length -gt $availableWidth / 3) {
                $suffix = $suffix.Substring(0, 10) + "..."
            }
            
            # Recalculate length
            $totalLength = $prefix.Length + $match.Length + $suffix.Length
            if ($totalLength -gt $availableWidth) {
                # If still too long, truncate further
                $cutLength = $totalLength - $availableWidth
                if ($suffix.Length -gt $cutLength) {
                    $suffix = $suffix.Substring(0, $suffix.Length - $cutLength)
                } else {
                    $suffix = ""
                }
            }
        }
        
        # Display with highlighting
        Write-Host $prefix -ForegroundColor White -NoNewline
        Write-Host $match -ForegroundColor Red -BackgroundColor Yellow -NoNewline
        if ($NoNewline) {
            Write-Host $suffix.PadRight($availableWidth - $prefix.Length - $match.Length) -ForegroundColor White -NoNewline
        } else {
            Write-Host $suffix.PadRight($availableWidth - $prefix.Length - $match.Length) -ForegroundColor White
        }
    } else {
        if ($NoNewline) {
            Write-Host $text.PadRight($colWidth - 2) -ForegroundColor White -NoNewline
        } else {
            Write-Host $text.PadRight($colWidth - 2) -ForegroundColor White
        }
    }
}

# Display footer and navigation
function Show-Footer {
    Write-Host ""
    Write-Host "-" * $consoleWidth -ForegroundColor DarkGray
    Write-Host " Navigation: [N]Next page [P]Previous page [Q]Quit [Number]Jump to page" -ForegroundColor Cyan
    Write-Host " Search: [S]Search [C]Clear search [R]Reset" -ForegroundColor Green
    Write-Host "-" * $consoleWidth -ForegroundColor DarkGray
}

# Initialize data
Initialize-Data

# Pagination settings
$pageSize = 40  # Display 40 rows per page (2 columns horizontally, 20 rows per column)
$totalItems = $global:currentItems.Count
$totalPages = [math]::Ceiling($totalItems / $pageSize)
if ($totalPages -eq 0) { $totalPages = 1 }
$currentPage = 1

# Console width settings
$consoleWidth = $Host.UI.RawUI.WindowSize.Width
if ($consoleWidth -lt 80) { $consoleWidth = 80 }  # Minimum width

# Column width calculation (even distribution across two columns)
$colWidth = [math]::Floor(($consoleWidth - 10) / 2)  # Subtract some margin
$col1Start = 2
$col2Start = $colWidth + 5

# Main loop
do {
    # Update pagination information
    $totalItems = $global:currentItems.Count
    $totalPages = [math]::Ceiling($totalItems / $pageSize)
    if ($totalPages -eq 0) { $totalPages = 1 }
    if ($currentPage -gt $totalPages) { $currentPage = $totalPages }
    
    Clear-Console
    Show-Header -page $currentPage -totalPages $totalPages
    Show-Statistics
    Show-Page -page $currentPage -items $global:currentItems -pageSize $pageSize
    Show-Footer
    
    # Get user input
    $userInput = Read-Host "`nEnter command"
    
    switch -Regex ($userInput.ToUpper()) {
        '^N$|^NEXT$' {
            if ($currentPage -lt $totalPages) { $currentPage++ }
        }
        '^P$|^PREV$|^PREVIOUS$' {
            if ($currentPage -gt 1) { $currentPage-- }
        }
        '^Q$|^QUIT$|^EXIT$' {
            Clear-Host
            return
        }
        '^S$|^SEARCH$' {
            $searchText = Read-Host "Enter file name to search (supports wildcard *)"
            if (![string]::IsNullOrWhiteSpace($searchText)) {
                Apply-Filter -filterText $searchText
                $currentPage = 1
            }
        }
        '^C$|^CLEAR$' {
            Apply-Filter -filterText ""
            $currentPage = 1
            Write-Host "Search condition cleared" -ForegroundColor Green
            Start-Sleep -Seconds 1
        }
        '^R$|^RESET$' {
            Apply-Filter -filterText ""
            $currentPage = 1
            Write-Host "Reset to all files" -ForegroundColor Green
            Start-Sleep -Seconds 1
        }
        '^\d+$' {
            $pageNum = [int]$userInput
            if ($pageNum -ge 1 -and $pageNum -le $totalPages) {
                $currentPage = $pageNum
            } else {
                Write-Host "Invalid page number. Please enter a number between 1 and $totalPages." -ForegroundColor Red
                Start-Sleep -Seconds 1
            }
        }
        default {
            Write-Host "Invalid command, please try again." -ForegroundColor Red
            Start-Sleep -Seconds 1
        }
    }
} while ($true)