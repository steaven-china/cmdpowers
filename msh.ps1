# mshl.ps1
# 用于在拥有MSYS2的Windows环境中打开shell的PowerShell脚本

param(
    [string]$ShellType = "ucrt64",  # 默认shell类型，可选：mingw64, mingw32, msys2, ucrt64, clang64等
    [string]$Msys2Path = "D:\msys64", # MSYS2的安装路径
    [string]$Msys2Shell = "bash" # 默认shell，通常是bash
)

# 构建完整的msys2_shell.cmd路径
$msys2ShellCmd = Join-Path -Path $Msys2Path -ChildPath "msys2_shell.cmd"

# 检查msys2_shell.cmd是否存在
if (-not (Test-Path $msys2ShellCmd)) {
    Write-Error "错误：找不到 msys2_shell.cmd 在路径: $msys2ShellCmd"
    Write-Host "请检查MSYS2安装路径是否正确，或者修改 `$Msys2Path 参数。"
    exit 1
}

# 构建命令参数
$arguments = @(
    "-defterm",
    "-no-start",
    "-use-full-path",
    "-here",
    "-$ShellType",
    "-shell", 
    $Msys2Shell
)

# 执行msys2_shell.cmd
Write-Host "Starting MSYS2 $ShellType shell..."
# Write-Host "执行: $msys2ShellCmd $($arguments -join ' ')"

try {
    # 使用Start-Process启动进程（可以捕获错误）
    $process = Start-Process -FilePath $msys2ShellCmd -ArgumentList $arguments -NoNewWindow -Wait -PassThru
    
    if ($process.ExitCode -ne 0) {
        Write-Warning "msys2_shell.cmd 退出，退出代码: $($process.ExitCode)"
    }
} catch {
    Write-Error "启动msys2_shell.cmd时出错: $_"
    exit 1
}
