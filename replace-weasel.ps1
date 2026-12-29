[CmdletBinding()]
param(
  [ValidateSet('Fixed', 'Original')]
  [string]$Mode = 'Fixed',
  [switch]$PauseAtEnd
)

$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$fixedHash = 'A255D8966485892FD26917D37D76694783CDC524AD1A4240221B44B68BDBF86A'
$originalHash = 'E7469CF6B2E1E47755F41EDF8C0C3C5A3E9F68FF4D7D019BD24024E3BA8A67BE'
# 历史补丁/DLL 哈希：只允许覆盖这些已知版本，避免误伤其他小狼毫版本。
$knownTargetHashes = @(
  $fixedHash,
  $originalHash,
  '1F802CDBF2C59F240EA1DAB100872407ABAAD4D472AC392B953DD4830F39D81',
  '7FE0CB8607F92B503D3CDB27E1DD9FC0733D07FBF97FB5586FD70F645261A86F',
  'CD4302E4CB1A2085DC3B388F2121AA36A3D2224794B906A21FBDC086EE0AAB64'
)

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$backupDir = Join-Path $scriptDir 'backup'
$logPath = Join-Path $scriptDir ("deploy-log-$stamp.txt")
$logLines = New-Object 'System.Collections.Generic.List[string]'
$exitCode = 1

function Write-Log {
  param(
    [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Message,
    [string]$Color = 'Gray'
  )
  Write-Host $Message -ForegroundColor $Color
  $script:logLines.Add(("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $Message))
}

# 普通用户双击时需要管理员权限才能替换 System32 与 Program Files 下的 DLL。
$currentIdentity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($currentIdentity)
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
  Write-Host '需要管理员权限，正在弹出 UAC 提权窗口……' -ForegroundColor Yellow
  $argLine = '-NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '" -Mode ' + $Mode + ' -PauseAtEnd'
  try {
    $child = Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argLine -Wait -PassThru
  } catch {
    Write-Host ('未能获得管理员权限：' + $_.Exception.Message) -ForegroundColor Red
    Read-Host '按回车键关闭'
    exit 1
  }
  exit $child.ExitCode
}

try {
  Write-Log '============================================================' Cyan
  Write-Log '  小狼毫 0.18.0 游戏候选框修复 · 一键替换/恢复工具' Cyan
  Write-Log '============================================================' Cyan

  $systemDll = Join-Path $env:SystemRoot 'System32\weasel.dll'
  $componentRoot = $null
  foreach ($key in @('HKLM:\SOFTWARE\Rime\Weasel', 'HKLM:\SOFTWARE\WOW6432Node\Rime\Weasel')) {
    try {
      $candidate = (Get-ItemProperty -LiteralPath $key -ErrorAction Stop).WeaselRoot
      if ($candidate -and (Test-Path -LiteralPath (Join-Path $candidate 'WeaselDeployer.exe'))) {
        $componentRoot = $candidate
        break
      }
    } catch {
      # 尝试下一个注册表位置或默认安装路径。
    }
  }
  if (-not $componentRoot) {
    foreach ($candidate in @('C:\Program Files\Rime\weasel-0.18.0', 'C:\Program Files\Rime\Weasel')) {
      if (Test-Path -LiteralPath (Join-Path $candidate 'WeaselDeployer.exe')) {
        $componentRoot = $candidate
        break
      }
    }
  }
  if (-not $componentRoot) {
    throw '找不到小狼毫安装目录（WeaselDeployer.exe）。请确认已安装小狼毫 0.18.0 x64。'
  }

  $installDll = Join-Path $componentRoot 'weaselx64.dll'
  $deployer = Join-Path $componentRoot 'WeaselDeployer.exe'

  if ($Mode -eq 'Fixed') {
    $modeText = '替换为第三版修复 DLL（A255D896…BDBF86A）'
    $sourcePath = Join-Path $scriptDir 'weaselx64-fixed-v3.dll'
    $expectedSourceHash = $fixedHash
  } else {
    $modeText = '恢复为官方 0.18.0 原始 DLL（E7469CF6…8A67BE）'
    $sourcePath = Join-Path $scriptDir 'weaselx64-original.dll'
    $expectedSourceHash = $originalHash
  }

  Write-Log ("操作模式：" + $modeText)
  Write-Log ("安装目录：" + $componentRoot)
  Write-Log ("System32：" + $systemDll)
  Write-Log ("安装目录 DLL：" + $installDll)
  Write-Log ''

  if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) {
    throw ("找不到源 DLL：" + $sourcePath)
  }
  $sourceHash = (Get-FileHash -LiteralPath $sourcePath -Algorithm SHA256).Hash
  if ($sourceHash -ne $expectedSourceHash) {
    throw ("源 DLL 哈希校验失败：" + $sourcePath + "（实际 " + $sourceHash + "）")
  }
  Write-Log ("[通过] 源 DLL 哈希校验：" + $sourceHash) Green

  foreach ($target in @($systemDll, $installDll)) {
    if (-not (Test-Path -LiteralPath $target -PathType Leaf)) {
      throw ("找不到目标文件：" + $target + "。请确认小狼毫 0.18.0 x64 已正确安装。")
    }
    $currentHash = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash
    if ($knownTargetHashes -notcontains $currentHash) {
      throw ("目标是不认识的小狼毫 DLL 版本，已停止以免误覆盖：" + $target + "（SHA-256=" + $currentHash + "）")
    }
  }

  New-Item -ItemType Directory -Force -Path $backupDir | Out-Null

  foreach ($target in @($systemDll, $installDll)) {
    $currentHash = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash
    if ($currentHash -eq $sourceHash) {
      Write-Log ("[跳过] 已经是目标版本：" + $target) DarkGray
      continue
    }

    $leaf = [System.IO.Path]::GetFileName($target)
    $backupPath = Join-Path $backupDir ($leaf + '.' + $stamp + '.bak')
    Copy-Item -LiteralPath $target -Destination $backupPath -Force
    Write-Log ("[备份] " + $target + " -> " + $backupPath)

    $tempPath = $target + '.rimegamefix.new'
    $oldPath = $target + '.rimegamefix.' + $stamp + '.old'
    try {
      Copy-Item -LiteralPath $sourcePath -Destination $tempPath -Force
      if ((Get-FileHash -LiteralPath $tempPath -Algorithm SHA256).Hash -ne $sourceHash) {
        throw '临时文件哈希校验失败'
      }
      # 先重命名旧 DLL，再把新 DLL 放到目标位置；正在加载旧 DLL 的进程不妨碍重命名。
      Move-Item -LiteralPath $target -Destination $oldPath -Force
      try {
        Move-Item -LiteralPath $tempPath -Destination $target -Force
      } catch {
        if (Test-Path -LiteralPath $oldPath) {
          Move-Item -LiteralPath $oldPath -Destination $target -Force
        }
        throw
      }
      if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ne $sourceHash) {
        throw '替换后哈希校验失败'
      }
      # 旧 DLL 可能仍被进程映射，删不掉时留待重启后清理，不影响新文件。
      Remove-Item -LiteralPath $oldPath -Force -ErrorAction SilentlyContinue
      Write-Log ("[成功] 已替换：" + $target) Green
    } catch {
      Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
      throw ("替换失败：" + $target + "：" + $_.Exception.Message)
    }
  }

  foreach ($target in @($systemDll, $installDll)) {
    $checkHash = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash
    if ($checkHash -ne $sourceHash) {
      throw ("部署后校验失败：" + $target + "（实际 " + $checkHash + "）")
    }
  }
  Write-Log ''
  Write-Log '[通过] 两个位置的 DLL 哈希均与源文件一致。' Green

  # 等待可能残留的部署进程，避免 WeaselDeployer /deploy 因互斥锁直接返回失败。
  foreach ($running in @(Get-Process -Name 'WeaselDeployer' -ErrorAction SilentlyContinue)) {
    Write-Log ("发现正在运行的 WeaselDeployer（PID " + $running.Id + "），先等待它结束……") Yellow
    try { $null = $running.WaitForExit(60000) } catch { }
    if (-not $running.HasExited) {
      throw '已有小狼毫部署进程正在运行，请等待它结束后再运行本脚本。'
    }
  }

  Write-Log ''
  Write-Log '正在重新部署小狼毫（WeaselDeployer.exe /deploy）……' Cyan
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $deployer
  $psi.Arguments = '/deploy'
  $psi.WorkingDirectory = $componentRoot
  $psi.UseShellExecute = $false
  $deployProcess = [System.Diagnostics.Process]::Start($psi)
  if (-not $deployProcess.WaitForExit(300000)) {
    Write-Log '重新部署已运行超过 5 分钟，可能仍在后台继续。请等待小狼毫托盘提示部署完成后再重启电脑。' Yellow
    Write-Log ('日志文件：' + $logPath)
    $exitCode = 2
  } else {
    $deployExitCode = $deployProcess.ExitCode
    if ($deployExitCode -ne 0) {
      throw ("重新部署失败（WeaselDeployer.exe /deploy 退出码 " + $deployExitCode + "）。请确认没有其他小狼毫部署任务正在进行，然后重试。")
    }
    Write-Log '[成功] 小狼毫重新部署已完成（WeaselDeployer.exe /deploy 退出码 0）。' Green
    if (Get-Process -Name 'WeaselServer' -ErrorAction SilentlyContinue) {
      Write-Log '检测到 WeaselServer 正在运行。' DarkGray
    } else {
      Write-Log '提示：当前 WeaselServer 未运行，启动小狼毫后会使用新部署的配置。' Yellow
    }
    $exitCode = 0
  }

  Write-Log ''
  if ($exitCode -eq 0) {
    Write-Log '================== 全部完成 ==================' Green
    Write-Log 'DLL 已替换，且已执行小狼毫重新部署。' Green
    Write-Log '重要：请立即重启电脑（最稳妥）。' Yellow
    Write-Log '文件已经替换，但重启前已经启动的程序仍在使用内存中的旧 DLL。' Yellow
    Write-Log '重启后先在记事本打中文确认候选框，再进入游戏测试。' Gray
  } else {
    Write-Log '替换和部署命令已发出，但重新部署仍在运行或需要你确认。' Yellow
    Write-Log '请等待小狼毫布置完成后再重启电脑。' Yellow
  }
  Write-Log ("日志文件：" + $logPath)
} catch {
  Write-Log ''
  Write-Log ('操作失败：' + $_.Exception.Message) Red
  Write-Log '如果替换被占用或权限问题阻挡，请先重启电脑后重试。' Yellow
  $exitCode = 1
} finally {
  try {
    Set-Content -LiteralPath $logPath -Value ($logLines -join [Environment]::NewLine) -Encoding UTF8 -ErrorAction Stop
  } catch {
    Write-Host ('写入日志失败：' + $_.Exception.Message) -ForegroundColor Red
  }
  if ($PauseAtEnd) {
    [void](Read-Host '按回车键关闭此窗口')
  }
}

exit $exitCode
